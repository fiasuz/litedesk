using System.Collections.Concurrent;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Net.WebSockets;
using System.Text;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using LiteDesk.Native;
using LiteDesk.Protocol;

namespace LiteDesk.Services;

// Host-mode WebSocket server. Port of the host-mode block of src/main.js:
// raw TcpListener (not HttpListener — see WebSocketHandshake.cs for why) +
// hand-rolled RFC6455 upgrade + WebSocket.CreateFromStream, single-viewer
// enforcement (extra connections get a "busy" close), password auth gate.
// Owns a ScreenCapture (started/stopped on ViewerConnected/Disconnected)
// whose frames are pushed to the viewer via SendFrameAsync, and a
// MouseInjector that incoming mouse-* messages are enqueued into.
public sealed class HostServer
{
    private readonly object _viewerLock = new();
    private readonly ScreenCapture _screenCapture = new();
    private readonly MouseInjector _mouseInjector = new();
    private readonly KeyInjector _keyInjector = new();

    private TcpListener? _listener;
    private CancellationTokenSource? _cts;
    private WebSocket? _viewerSocket;
    private string _password = "";

    // Set while a client's password has checked out but the host hasn't
    // approved or declined it yet (see ConnectionRequested / ApproveConnection
    // / DeclineConnection). Counts as occupying the single connection slot,
    // same as _viewerSocket, so a second connection attempt during the wait
    // is still rejected as busy.
    private TaskCompletionSource<bool>? _pendingApprovalTcs;

    // Exposing the WebSocket server to the whole internet via a Cloudflare
    // Tunnel (see CloudflareTunnelService) turns the previously-harmless
    // "no rate limiting" PIN check into a real brute-force risk. Track
    // failed attempts per remote IP and temporarily lock out repeat
    // offenders — reset on Start()/Stop() since it's an in-memory-only,
    // best-effort guard, not a persisted security boundary.
    private const int MaxAuthFailuresBeforeLockout = 5;
    private static readonly TimeSpan AuthLockoutWindow = TimeSpan.FromMinutes(5);
    private readonly ConcurrentDictionary<IPAddress, AuthAttemptState> _authFailures = new();

    private sealed class AuthAttemptState
    {
        public int FailureCount;
        public DateTime WindowStartUtc;
        public DateTime LockedUntilUtc;
    }

    public event Action? ViewerConnected;
    public event Action? ViewerDisconnected;
    public event Action<string>? ServerError;
    public event Action<WireMessage>? MouseMessageReceived;
    // Fired once a connecting client's password checks out, carrying its
    // remote address (null if it couldn't be determined) — the host must
    // call ApproveConnection() or DeclineConnection() before the session
    // actually starts.
    public event Action<string?>? ConnectionRequested;

    // RTT (ms) measured from a pong that echoed a ping this host sent — see
    // SendPingAsync(). OutgoingStatsUpdated reports real capture throughput
    // (frames/sec, kbit/sec) once a second, computed from the same frames
    // actually pushed to the viewer, not a guessed number.
    public event Action<double>? PongReceived;
    public event Action<int, double>? OutgoingStatsUpdated;

    public bool IsRunning => _listener is not null;
    public bool HasViewer { get { lock (_viewerLock) { return _viewerSocket is not null; } } }
    public string? CurrentPassword => IsRunning ? _password : null;

    private int _frameCountThisSecond;
    private long _byteCountThisSecond;
    private System.Threading.Timer? _statsTimer;

    // A WebSocket allows one SendAsync at a time; frames, pings and pongs
    // used to be fired concurrently, so overlapping sends threw and were
    // silently dropped. Every send now goes through this lock.
    private readonly SemaphoreSlim _sendLock = new(1, 1);

    // Frame flow control. Pushing ~30fps of JPEGs into a tunnel that can't
    // carry them filled cloudflared's and the kernel's buffers, so every
    // frame — and every pong — waited behind seconds of older frames: the
    // FPS drop and climbing ping. Now at most one frame send is outstanding,
    // at most MaxFramesInFlight frames are unacknowledged once the viewer
    // sends "frame-ack", and a frame captured while busy replaces any older
    // waiting one so the newest picture goes out next.
    private const int MaxFramesInFlight = 2;
    private readonly object _flowLock = new();
    private bool _viewerSendsAcks;
    private int _framesInFlight;
    private bool _frameSendInProgress;
    private byte[]? _waitingFrame;
    private DateTime _lastAckUtc = DateTime.UtcNow;

    public HostServer()
    {
        // Capture only runs while someone's actually watching — start/stop
        // it (and the mouse injector) off the same connected/disconnected
        // events the UI subscribes to, rather than for the whole lifetime
        // of "host mode is on".
        ViewerConnected += OnViewerConnectedStartCaptureAndInjection;
        ViewerDisconnected += OnViewerDisconnectedStopCaptureAndInjection;

        _screenCapture.FrameCaptured += frame => _ = SendFrameAsync(frame);
        _screenCapture.CaptureError += msg => ServerError?.Invoke(msg);
    }

    private void OnViewerConnectedStartCaptureAndInjection()
    {
        (int width, int height) = ScreenCapture.GetPrimaryMonitorSize();
        _mouseInjector.FrameWidth = width;
        _mouseInjector.FrameHeight = height;
        _mouseInjector.Start();
        _keyInjector.Start();
        _screenCapture.Start();

        _frameCountThisSecond = 0;
        _byteCountThisSecond = 0;
        _statsTimer = new System.Threading.Timer(_ =>
        {
            int fps = Interlocked.Exchange(ref _frameCountThisSecond, 0);
            long bytes = Interlocked.Exchange(ref _byteCountThisSecond, 0);
            double kbps = bytes * 8.0 / 1000.0;
            OutgoingStatsUpdated?.Invoke(fps, kbps);
        }, null, 1000, 1000);
    }

    private void OnViewerDisconnectedStopCaptureAndInjection()
    {
        _screenCapture.Stop();
        _mouseInjector.Stop();
        _keyInjector.Stop();
        _statsTimer?.Dispose();
        _statsTimer = null;
    }

    // Proactively probes the connected viewer's latency — called on a
    // ~2s UI timer while a viewer is connected. The viewer replies with a
    // pong (see RunConnectionAsync) that PongReceived reports as RTT ms.
    public async Task SendPingAsync()
    {
        WebSocket? socket;
        lock (_viewerLock) { socket = _viewerSocket; }
        if (socket is null || socket.State != WebSocketState.Open) return;

        double ts = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() / 1000.0;
        try
        {
            await SendJsonAsync(socket, new PingMessage { Ts = ts }, CancellationToken.None).ConfigureAwait(false);
        }
        catch
        {
            // Viewer likely disconnecting; the receive loop will observe it.
        }
    }

    public (bool Success, string? Error) Start(int port, string password)
    {
        Stop();
        _password = password;

        try
        {
            _listener = new TcpListener(IPAddress.Loopback, port);
            _listener.Start();
        }
        catch (Exception ex)
        {
            _listener = null;
            return (false, ex.Message);
        }

        _cts = new CancellationTokenSource();
        _ = AcceptLoopAsync(_listener, _cts.Token);
        return (true, null);
    }

    public void Stop()
    {
        _cts?.Cancel();
        _cts = null;

        try { _listener?.Stop(); } catch { /* ignore */ }
        _listener = null;
        _authFailures.Clear();

        _screenCapture.Stop();
        _mouseInjector.Stop();
        _keyInjector.Stop();

        lock (_viewerLock)
        {
            // Unblocks any RunConnectionAsync currently awaiting a decision.
            _pendingApprovalTcs?.TrySetResult(false);
            _pendingApprovalTcs = null;
            try { _viewerSocket?.Abort(); } catch { /* ignore */ }
            _viewerSocket = null;
        }
    }

    /// The host allowed the connection currently awaiting a decision through.
    public void ApproveConnection()
    {
        lock (_viewerLock)
        {
            _pendingApprovalTcs?.TrySetResult(true);
            _pendingApprovalTcs = null;
        }
    }

    /// The host turned down the connection currently awaiting a decision.
    public void DeclineConnection()
    {
        lock (_viewerLock)
        {
            _pendingApprovalTcs?.TrySetResult(false);
            _pendingApprovalTcs = null;
        }
    }

    // Sends a raw JPEG byte buffer as one binary WebSocket message to the
    // single authenticated viewer, if any — matches the wire protocol's "no
    // envelope, frame boundary is the WS frame boundary" contract. Subject
    // to the flow control described at _flowLock.
    public async Task SendFrameAsync(byte[] jpegBytes)
    {
        lock (_flowLock)
        {
            if (!CanSendFrameLocked())
            {
                _waitingFrame = jpegBytes;
                return;
            }
            _frameSendInProgress = true;
            _framesInFlight++;
        }
        await TransmitFramesAsync(jpegBytes).ConfigureAwait(false);
    }

    private bool CanSendFrameLocked()
    {
        if (_frameSendInProgress) return false;
        if (!_viewerSendsAcks) return true;
        if (_framesInFlight >= MaxFramesInFlight && DateTime.UtcNow - _lastAckUtc > TimeSpan.FromSeconds(3))
        {
            // An ack got lost or the viewer stalled; don't freeze the picture.
            _framesInFlight = 0;
        }
        return _framesInFlight < MaxFramesInFlight;
    }

    // Sends `first`, then keeps sending whatever frame was parked in
    // _waitingFrame meanwhile, as long as flow control allows.
    private async Task TransmitFramesAsync(byte[] first)
    {
        byte[]? next = first;
        while (next is not null)
        {
            WebSocket? socket;
            lock (_viewerLock) { socket = _viewerSocket; }
            if (socket is not null && socket.State == WebSocketState.Open)
            {
                await _sendLock.WaitAsync().ConfigureAwait(false);
                try
                {
                    await socket.SendAsync(next, WebSocketMessageType.Binary, true, CancellationToken.None)
                        .ConfigureAwait(false);
                    Interlocked.Increment(ref _frameCountThisSecond);
                    Interlocked.Add(ref _byteCountThisSecond, next.Length);
                }
                catch
                {
                    // Viewer likely disconnected; the connection's receive
                    // loop will observe the close and raise ViewerDisconnected.
                }
                finally
                {
                    _sendLock.Release();
                }
            }

            lock (_flowLock)
            {
                _frameSendInProgress = false;
                next = TakeWaitingFrameLocked();
            }
        }
    }

    private byte[]? TakeWaitingFrameLocked()
    {
        if (_waitingFrame is null || !CanSendFrameLocked()) return null;
        byte[] frame = _waitingFrame;
        _waitingFrame = null;
        _frameSendInProgress = true;
        _framesInFlight++;
        return frame;
    }

    private void OnFrameAck()
    {
        byte[]? next;
        lock (_flowLock)
        {
            _lastAckUtc = DateTime.UtcNow;
            if (_viewerSendsAcks)
            {
                _framesInFlight = Math.Max(0, _framesInFlight - 1);
            }
            else
            {
                // Frames sent before the first ack were never counted down.
                _viewerSendsAcks = true;
                _framesInFlight = 0;
            }
            next = TakeWaitingFrameLocked();
        }
        if (next is not null) _ = TransmitFramesAsync(next);
    }

    private void ResetFlowControl()
    {
        lock (_flowLock)
        {
            _viewerSendsAcks = false;
            _framesInFlight = 0;
            _frameSendInProgress = false;
            _waitingFrame = null;
            _lastAckUtc = DateTime.UtcNow;
        }
    }

    private async Task AcceptLoopAsync(TcpListener listener, CancellationToken ct)
    {
        try
        {
            while (!ct.IsCancellationRequested)
            {
                TcpClient client = await listener.AcceptTcpClientAsync(ct).ConfigureAwait(false);
                _ = HandleClientAsync(client, ct);
            }
        }
        catch (Exception ex) when (ex is OperationCanceledException or ObjectDisposedException)
        {
            // Normal on Stop().
        }
        catch (Exception ex)
        {
            ServerError?.Invoke(ex.Message);
        }
    }

    private async Task HandleClientAsync(TcpClient client, CancellationToken ct)
    {
        using (client)
        {
            client.NoDelay = true;
            IPAddress? remoteAddress = (client.Client.RemoteEndPoint as IPEndPoint)?.Address;
            if (IsLockedOut(remoteAddress))
            {
                // Too many recent failed PIN attempts from this address —
                // drop silently, don't even spend a handshake on it.
                return;
            }

            NetworkStream stream = client.GetStream();

            bool handshakeOk;
            try
            {
                handshakeOk = await WebSocketHandshake.PerformServerHandshakeAsync(stream, ct).ConfigureAwait(false);
            }
            catch
            {
                return;
            }
            if (!handshakeOk) return;

            WebSocket socket = WebSocket.CreateFromStream(
                stream, isServer: true, subProtocol: null, keepAliveInterval: TimeSpan.Zero);

            bool busy;
            lock (_viewerLock) { busy = _viewerSocket is not null || _pendingApprovalTcs is not null; }

            if (busy)
            {
                // Matches src/main.js: socket.close(1000, 'busy') for any
                // connection attempt while one viewer is already active or
                // another one is awaiting the host's approval.
                try
                {
                    await socket.CloseAsync(WebSocketCloseStatus.NormalClosure, "busy", ct).ConfigureAwait(false);
                }
                catch { /* ignore */ }
                return;
            }

            try
            {
                await RunConnectionAsync(socket, remoteAddress, ct).ConfigureAwait(false);
            }
            catch (Exception ex)
            {
                ServerError?.Invoke(ex.Message);
            }
            finally
            {
                bool wasViewer;
                lock (_viewerLock)
                {
                    wasViewer = ReferenceEquals(_viewerSocket, socket);
                    if (wasViewer) _viewerSocket = null;
                }
                if (wasViewer)
                {
                    ResetFlowControl();
                    ViewerDisconnected?.Invoke();
                }
            }
        }
    }

    private async Task RunConnectionAsync(WebSocket socket, IPAddress? remoteAddress, CancellationToken ct)
    {
        var buffer = new ArraySegment<byte>(new byte[64 * 1024]);
        bool authenticated = false;

        while (socket.State == WebSocketState.Open && !ct.IsCancellationRequested)
        {
            string? text = await ReceiveTextMessageAsync(socket, buffer, ct).ConfigureAwait(false);
            if (text is null) break;

            WireMessage? msg = WireMessageParser.TryParse(text);
            if (msg is null) continue;

            if (!authenticated)
            {
                // Matches src/main.js: "if (!socket.authenticated) return"
                // for anything before a successful auth message.
                if (msg is not AuthMessage auth) continue;

                if (auth.Password == _password)
                {
                    ClearAuthFailures(remoteAddress);

                    // Password matches, but don't finish the connection yet —
                    // park it and let the host approve or decline first.
                    var approvalTcs = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
                    lock (_viewerLock) { _pendingApprovalTcs = approvalTcs; }
                    ConnectionRequested?.Invoke(remoteAddress?.ToString());

                    bool approved;
                    try
                    {
                        approved = await approvalTcs.Task.WaitAsync(ct).ConfigureAwait(false);
                    }
                    catch (OperationCanceledException)
                    {
                        // Server stopped (or the connection's own token fired)
                        // while the request was still pending.
                        break;
                    }
                    finally
                    {
                        lock (_viewerLock)
                        {
                            if (ReferenceEquals(_pendingApprovalTcs, approvalTcs)) _pendingApprovalTcs = null;
                        }
                    }

                    if (!approved)
                    {
                        // Reuses auth-fail — a viewer already knows how to
                        // render it as a rejected connection attempt — rather
                        // than adding a new wire message an older/other-
                        // platform viewer wouldn't understand.
                        try
                        {
                            await SendJsonAsync(socket, new AuthFailMessage(), ct).ConfigureAwait(false);
                            await socket.CloseAsync(WebSocketCloseStatus.NormalClosure, null, ct).ConfigureAwait(false);
                        }
                        catch { /* client likely already gone */ }
                        break;
                    }

                    authenticated = true;
                    (int w, int h) = ScreenCapture.GetPrimaryMonitorSize();
                    try
                    {
                        await SendJsonAsync(socket, new AuthOkMessage { Width = w, Height = h }, ct).ConfigureAwait(false);
                    }
                    catch
                    {
                        // Client disconnected while the host was deciding.
                        break;
                    }

                    ResetFlowControl();
                    lock (_viewerLock) { _viewerSocket = socket; }
                    ViewerConnected?.Invoke();
                }
                else
                {
                    RecordAuthFailure(remoteAddress);
                    // Slow down automated brute-forcing now that this port
                    // may be reachable from the whole internet via tunnel.
                    await Task.Delay(500, ct).ConfigureAwait(false);
                    await SendJsonAsync(socket, new AuthFailMessage(), ct).ConfigureAwait(false);
                    try
                    {
                        await socket.CloseAsync(WebSocketCloseStatus.NormalClosure, null, ct).ConfigureAwait(false);
                    }
                    catch { /* ignore */ }
                    break;
                }
                continue;
            }

            if (msg is MouseMoveMessage or MouseDownMessage or MouseUpMessage or MouseScrollMessage)
            {
                _mouseInjector.Enqueue(msg);
                MouseMessageReceived?.Invoke(msg);
            }
            else if (msg is KeyDownMessage or KeyUpMessage)
            {
                _keyInjector.Enqueue(msg);
            }
            else if (msg is FrameAckMessage)
            {
                OnFrameAck();
            }
            else if (msg is PingMessage ping)
            {
                await SendJsonAsync(socket, new PongMessage { Ts = ping.Ts }, ct).ConfigureAwait(false);
            }
            else if (msg is PongMessage pong)
            {
                double nowSeconds = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() / 1000.0;
                PongReceived?.Invoke((nowSeconds - pong.Ts) * 1000.0);
            }
        }
    }

    private bool IsLockedOut(IPAddress? address)
    {
        if (address is null) return false;
        if (!_authFailures.TryGetValue(address, out AuthAttemptState? state)) return false;
        lock (state) { return DateTime.UtcNow < state.LockedUntilUtc; }
    }

    private void RecordAuthFailure(IPAddress? address)
    {
        if (address is null) return;

        AuthAttemptState state = _authFailures.GetOrAdd(address, _ => new AuthAttemptState());
        lock (state)
        {
            DateTime now = DateTime.UtcNow;
            if (now - state.WindowStartUtc > AuthLockoutWindow)
            {
                state.WindowStartUtc = now;
                state.FailureCount = 0;
            }

            state.FailureCount++;
            if (state.FailureCount >= MaxAuthFailuresBeforeLockout)
            {
                state.LockedUntilUtc = now + AuthLockoutWindow;
            }
        }
    }

    private void ClearAuthFailures(IPAddress? address)
    {
        if (address is not null) _authFailures.TryRemove(address, out _);
    }

    private async Task SendJsonAsync(WebSocket socket, WireMessage message, CancellationToken ct)
    {
        string json = JsonSerializer.Serialize(message, message.GetType());
        byte[] bytes = Encoding.UTF8.GetBytes(json);
        await _sendLock.WaitAsync(ct).ConfigureAwait(false);
        try
        {
            await socket.SendAsync(bytes, WebSocketMessageType.Text, true, ct).ConfigureAwait(false);
        }
        finally
        {
            _sendLock.Release();
        }
    }

    // ReceiveAsync can fragment a logical message across multiple calls
    // (unlike Node's `ws`, which hands back one assembled Buffer per
    // 'message' event) — loop until EndOfMessage before treating the bytes
    // as a complete JSON text message.
    private static async Task<string?> ReceiveTextMessageAsync(WebSocket socket, ArraySegment<byte> buffer, CancellationToken ct)
    {
        using var ms = new MemoryStream();

        while (true)
        {
            WebSocketReceiveResult result;
            try
            {
                result = await socket.ReceiveAsync(buffer, ct).ConfigureAwait(false);
            }
            catch (Exception ex) when (ex is WebSocketException or OperationCanceledException or ObjectDisposedException)
            {
                return null;
            }

            if (result.MessageType == WebSocketMessageType.Close)
            {
                try
                {
                    await socket.CloseAsync(WebSocketCloseStatus.NormalClosure, null, ct).ConfigureAwait(false);
                }
                catch { /* ignore */ }
                return null;
            }

            if (result.MessageType == WebSocketMessageType.Binary)
            {
                // The host never expects binary from a viewer in this
                // protocol; drain the rest of the frame so the stream stays
                // in sync, then keep waiting for a real text message.
                while (!result.EndOfMessage)
                {
                    result = await socket.ReceiveAsync(buffer, ct).ConfigureAwait(false);
                }
                continue;
            }

            ms.Write(buffer.Array!, buffer.Offset, result.Count);
            if (result.EndOfMessage)
            {
                return Encoding.UTF8.GetString(ms.ToArray());
            }
        }
    }
}
