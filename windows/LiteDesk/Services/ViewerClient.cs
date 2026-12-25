using System.IO;
using System.Net;
using System.Net.Http;
using System.Net.Sockets;
using System.Net.WebSockets;
using System.Text;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using LiteDesk.Protocol;

namespace LiteDesk.Services;

// Viewer-mode WebSocket client. Port of the viewer-mode block of
// src/main.js: ClientWebSocket (fully RFC6455-compliant out of the box, no
// hand-rolled framing needed on this side), auth handshake, then a receive
// loop that surfaces binary frames and forwards outgoing mouse events.
// FrameReceived hands back raw JPEG bytes; Views/ViewerView.xaml.cs decodes
// and renders them and drives SendMouseEventAsync from local input.
public sealed class ViewerClient
{
    private ClientWebSocket? _socket;
    private CancellationTokenSource? _cts;
    // Owns the connection the socket was upgraded from; disposed together
    // with the socket rather than right after connecting.
    private HttpMessageInvoker? _invoker;

    // ClientWebSocket allows only one outstanding SendAsync at a time; a
    // second concurrent call throws InvalidOperationException. MouseMove
    // fires fire-and-forget on every pointer move (up to ~40/s), so without
    // serializing here, a move whose send is still in flight when the next
    // one starts would throw and get silently dropped by the catch below —
    // live cursor movement would go missing while rarer MouseDown/Up sends
    // (which don't overlap) kept working.
    private readonly SemaphoreSlim _sendLock = new(1, 1);

    public event Action<byte[]>? FrameReceived;
    public event Action? ConnectionClosed;
    // RTT (ms) measured from a pong that echoed a ping this client sent —
    // see SendPingAsync(). The host may also ping this client at any time;
    // that's answered with an immediate pong inside ReceiveLoopAsync.
    public event Action<double>? PongReceived;

    public bool IsConnected => _socket?.State == WebSocketState.Open;

    // A freshly created tunnel can need ~30s before its name resolves
    // everywhere and the edge routes to it; keep retrying that long.
    private static readonly TimeSpan ConnectWindow = TimeSpan.FromSeconds(45);
    private static readonly TimeSpan AttemptTimeout = TimeSpan.FromSeconds(8);

    // Builds a `wss://` URL with no explicit port — Cloudflare terminates
    // TLS at its edge on the implicit 443, and `host` is a Cloudflare Tunnel
    // hostname like "xxxx.trycloudflare.com".
    //
    // Attempts alternate between the system resolver and a DNS-over-HTTPS
    // lookup (PublicDns). The system resolver is what failed before: asked
    // before the new tunnel name existed, Windows' DNS cache and the ISP
    // resolver keep answering NXDOMAIN for minutes ("Unable to connect to
    // the remote server"). The DoH path connects to the resolved edge IP
    // directly; TLS SNI and the Host header still carry the tunnel name.
    public async Task<(bool Success, string? Error, int Width, int Height)> ConnectAsync(
        string host, string password)
    {
        Disconnect();

        var uri = new Uri($"wss://{host}/");
        DateTime deadline = DateTime.UtcNow + ConnectWindow;
        ClientWebSocket? socket = null;
        HttpMessageInvoker? socketInvoker = null;
        string lastError = "Ulanib bo'lmadi";

        for (int attempt = 0; socket is null; attempt++)
        {
            if (attempt > 0)
            {
                if (DateTime.UtcNow >= deadline) return (false, lastError, 0, 0);
                if (attempt > 1) await Task.Delay(1500).ConfigureAwait(false);
            }

            IPAddress[]? pinned = null;
            if (attempt % 2 == 1)
            {
                var (outcome, addresses) = await PublicDns.ResolveIPv4Async(host).ConfigureAwait(false);
                if (outcome != PublicDns.Outcome.Resolved)
                {
                    lastError = "Manzil topilmadi (DNS)";
                    continue;
                }
                pinned = addresses;
            }

            var candidate = new ClientWebSocket();
            using var attemptCts = new CancellationTokenSource(AttemptTimeout);
            HttpMessageInvoker invoker = CreateInvoker(pinned);
            try
            {
                await candidate.ConnectAsync(uri, invoker, attemptCts.Token).ConfigureAwait(false);
                socket = candidate;
                socketInvoker = invoker;
            }
            catch (Exception ex)
            {
                candidate.Dispose();
                invoker.Dispose();
                lastError = DescribeError(ex);
                DebugLog($"CONNECT attempt {attempt} ({(pinned is null ? "system dns" : "doh")}) failed: {lastError}");
            }
        }

        var cts = new CancellationTokenSource();

        _socket = socket;
        _cts = cts;
        _invoker = socketInvoker;

        try
        {
            var auth = new AuthMessage { Password = password };
            string authJson = JsonSerializer.Serialize(auth, auth.GetType());
            await socket.SendAsync(Encoding.UTF8.GetBytes(authJson), WebSocketMessageType.Text, true, cts.Token)
                .ConfigureAwait(false);

            string? replyJson = await ReceiveOneTextMessageAsync(socket, cts.Token).ConfigureAwait(false);
            if (replyJson is null)
            {
                return (false, "Ulanib bo'lmadi (server yopiq yoki band)", 0, 0);
            }

            WireMessage? reply = WireMessageParser.TryParse(replyJson);
            switch (reply)
            {
                case AuthOkMessage ok:
                    DebugLog($"CONNECTED width={ok.Width} height={ok.Height}");
                    _ = ReceiveLoopAsync(socket, cts.Token);
                    return (true, null, ok.Width, ok.Height);
                case AuthFailMessage:
                    return (false, "Parol noto'g'ri", 0, 0);
                default:
                    return (false, "Kutilmagan javob", 0, 0);
            }
        }
        catch (Exception ex)
        {
            return (false, ex.Message, 0, 0);
        }
    }

    // `pinned` = addresses to connect to instead of resolving the host name.
    private static HttpMessageInvoker CreateInvoker(IPAddress[]? pinned)
    {
        var handler = new SocketsHttpHandler
        {
            ConnectTimeout = AttemptTimeout,
            ConnectCallback = async (context, ct) =>
            {
                var tcp = new Socket(SocketType.Stream, ProtocolType.Tcp) { NoDelay = true };
                try
                {
                    if (pinned is { Length: > 0 })
                    {
                        await tcp.ConnectAsync(pinned, context.DnsEndPoint.Port, ct).ConfigureAwait(false);
                    }
                    else
                    {
                        await tcp.ConnectAsync(context.DnsEndPoint, ct).ConfigureAwait(false);
                    }
                    return new NetworkStream(tcp, ownsSocket: true);
                }
                catch
                {
                    tcp.Dispose();
                    throw;
                }
            },
        };
        return new HttpMessageInvoker(handler, disposeHandler: true);
    }

    // "Unable to connect to the remote server" alone hides the actual cause
    // (DNS, refused, TLS, HTTP 530 from a tunnel that isn't routable yet).
    private static string DescribeError(Exception ex)
    {
        if (ex is OperationCanceledException) return "Ulanib bo'lmadi (vaqt tugadi)";
        var parts = new List<string>();
        for (Exception? e = ex; e is not null; e = e.InnerException)
        {
            if (!parts.Contains(e.Message)) parts.Add(e.Message);
        }
        return string.Join(" — ", parts);
    }

    public void Disconnect()
    {
        _cts?.Cancel();
        _cts?.Dispose();
        _cts = null;

        try { _socket?.Abort(); } catch { /* ignore */ }
        _socket?.Dispose();
        _socket = null;
        _invoker?.Dispose();
        _invoker = null;
    }

    // Sends mouse-move/down/up/scroll messages while connected; driven by
    // Views/ViewerView.xaml.cs's local input capture.
    // TEMP DIAGNOSTIC — remove once the live-move bug is root-caused.
    private static readonly object DebugLogLock = new();
    private static void DebugLog(string line)
    {
        try
        {
            // %TEMP%, not Desktop: some Windows setups redirect Desktop to a
            // synced/locked OneDrive folder, which can silently fail writes;
            // %TEMP% is always a plain local, writable folder.
            string path = Path.Combine(Path.GetTempPath(), "litedesk-viewer-debug.log");
            lock (DebugLogLock)
            {
                File.AppendAllText(path, $"{DateTime.Now:HH:mm:ss.fff} {line}{Environment.NewLine}");
            }
        }
        catch { /* diagnostic only */ }
    }

    // Proactively probes the host's latency — called on a ~2s UI timer while
    // connected. The host replies with a pong (see HostServer.RunConnectionAsync)
    // that PongReceived reports as RTT ms.
    public Task SendPingAsync() =>
        SendMouseEventAsync(new PingMessage { Ts = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() / 1000.0 });

    public async Task SendMouseEventAsync(WireMessage message)
    {
        ClientWebSocket? socket = _socket;
        if (socket is null || socket.State != WebSocketState.Open)
        {
            DebugLog($"SKIP (socket not open) {message.Type}");
            return;
        }

        await _sendLock.WaitAsync().ConfigureAwait(false);
        try
        {
            if (socket.State != WebSocketState.Open) return;

            string json = JsonSerializer.Serialize(message, message.GetType());
            DebugLog($"SEND {json}");
            await socket.SendAsync(Encoding.UTF8.GetBytes(json), WebSocketMessageType.Text, true, CancellationToken.None)
                .ConfigureAwait(false);
        }
        catch
        {
            // Connection likely closing; the receive loop will raise
            // ConnectionClosed.
        }
        finally
        {
            _sendLock.Release();
        }
    }

    // Tells the host this frame arrived so it can send the next one (see
    // HostServer's flow control). Kept off SendMouseEventAsync's debug log:
    // it fires once per frame.
    private static readonly byte[] FrameAckJson =
        Encoding.UTF8.GetBytes(JsonSerializer.Serialize(new FrameAckMessage()));

    private async Task SendFrameAckAsync(ClientWebSocket socket)
    {
        await _sendLock.WaitAsync().ConfigureAwait(false);
        try
        {
            if (socket.State == WebSocketState.Open)
            {
                await socket.SendAsync(FrameAckJson, WebSocketMessageType.Text, true, CancellationToken.None)
                    .ConfigureAwait(false);
            }
        }
        catch
        {
            // Connection closing; the receive loop raises ConnectionClosed.
        }
        finally
        {
            _sendLock.Release();
        }
    }

    private static async Task<string?> ReceiveOneTextMessageAsync(ClientWebSocket socket, CancellationToken ct)
    {
        var buffer = new ArraySegment<byte>(new byte[64 * 1024]);
        using var ms = new MemoryStream();

        WebSocketReceiveResult result;
        do
        {
            result = await socket.ReceiveAsync(buffer, ct).ConfigureAwait(false);
            if (result.MessageType == WebSocketMessageType.Close) return null;
            ms.Write(buffer.Array!, buffer.Offset, result.Count);
        } while (!result.EndOfMessage);

        return Encoding.UTF8.GetString(ms.ToArray());
    }

    private async Task ReceiveLoopAsync(ClientWebSocket socket, CancellationToken ct)
    {
        var buffer = new ArraySegment<byte>(new byte[256 * 1024]);

        try
        {
            while (socket.State == WebSocketState.Open && !ct.IsCancellationRequested)
            {
                using var ms = new MemoryStream();
                WebSocketMessageType? messageType = null;
                WebSocketReceiveResult result;
                bool closed = false;

                do
                {
                    result = await socket.ReceiveAsync(buffer, ct).ConfigureAwait(false);
                    messageType ??= result.MessageType;
                    if (result.MessageType == WebSocketMessageType.Close) { closed = true; break; }
                    ms.Write(buffer.Array!, buffer.Offset, result.Count);
                } while (!result.EndOfMessage);

                if (closed) break;

                if (messageType == WebSocketMessageType.Binary)
                {
                    FrameReceived?.Invoke(ms.ToArray());
                    _ = SendFrameAckAsync(socket);
                }
                else if (messageType == WebSocketMessageType.Text)
                {
                    // Only ping/pong are expected here post-handshake (the
                    // host may probe latency at any time, same as this
                    // client does via SendPingAsync); anything else is
                    // ignored rather than treated as a protocol error.
                    string text = Encoding.UTF8.GetString(ms.ToArray());
                    WireMessage? reply = WireMessageParser.TryParse(text);
                    if (reply is PingMessage ping)
                    {
                        _ = SendMouseEventAsync(new PongMessage { Ts = ping.Ts });
                    }
                    else if (reply is PongMessage pong)
                    {
                        double nowSeconds = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() / 1000.0;
                        PongReceived?.Invoke((nowSeconds - pong.Ts) * 1000.0);
                    }
                }
            }
        }
        catch (Exception ex) when (ex is WebSocketException or OperationCanceledException or ObjectDisposedException)
        {
            // Falls through to ConnectionClosed below.
        }
        finally
        {
            ConnectionClosed?.Invoke();
        }
    }
}
