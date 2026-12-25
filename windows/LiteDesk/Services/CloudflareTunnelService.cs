using System;
using System.Diagnostics;
using System.IO;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;

namespace LiteDesk.Services;

public enum TunnelStatus
{
    Idle,
    Starting,
    Running,
    Failed,
}

// Immutable status + payload pair reported by CloudflareTunnelService. Only
// Url is set when Status == Running; only Error is set when Status == Failed.
public sealed class TunnelState
{
    public TunnelStatus Status { get; }
    public string? Url { get; }
    public string? Error { get; }

    private TunnelState(TunnelStatus status, string? url, string? error)
    {
        Status = status;
        Url = url;
        Error = error;
    }

    public static readonly TunnelState Idle = new(TunnelStatus.Idle, null, null);
    public static readonly TunnelState Starting = new(TunnelStatus.Starting, null, null);
    public static TunnelState Running(string url) => new(TunnelStatus.Running, url, null);
    public static TunnelState Failed(string error) => new(TunnelStatus.Failed, null, error);
}

// Wraps a bundled `cloudflared` "quick tunnel" so the host's local WebSocket
// server becomes reachable from the public internet without any router
// port-forwarding: cloudflared opens an outbound connection to Cloudflare's
// edge, which hands back a random *.trycloudflare.com URL that proxies
// straight through to http://localhost:<port>. No Cloudflare account or
// paid relay server needed.
public sealed class CloudflareTunnelService
{
    private static readonly Regex TunnelUrlPattern =
        new(@"https://[a-z0-9-]+\.trycloudflare\.com", RegexOptions.Compiled);

    private Process? _process;
    private bool _urlReported;

    // The URL cloudflared printed is held back until the tunnel has an edge
    // connection and the name resolves publicly — see PublishWhenResolvableAsync.
    private readonly object _lock = new();
    private string? _pendingUrl;
    private bool _edgeRegistered;
    private CancellationTokenSource? _publishCts;
    private int _generation;

    public event Action<TunnelState>? StateChanged;

    // Lets a freshly (re)constructed view read the current state instead of
    // only ever reacting to StateChanged — needed once hosting is owned by
    // MainWindow and outlives any single HomeView instance (see HomeView).
    public TunnelState CurrentState { get; private set; } = TunnelState.Idle;

    // Pure/testable: extracts a quick-tunnel URL from one line of cloudflared
    // output (it prints the assigned URL to stderr), or null if absent.
    public static string? TryExtractTunnelUrl(string line)
    {
        Match match = TunnelUrlPattern.Match(line);
        return match.Success ? match.Value : null;
    }

    // Prefers the binary bundled next to LiteDesk.exe (see the
    // EnsureCloudflared MSBuild target in LiteDesk.csproj); falls back to
    // PATH for a manually-installed cloudflared during development.
    public static string? ResolveCloudflaredPath()
    {
        string bundled = Path.Combine(AppContext.BaseDirectory, "cloudflared.exe");
        if (File.Exists(bundled)) return bundled;

        string? pathEnv = Environment.GetEnvironmentVariable("PATH");
        if (pathEnv is null) return null;

        foreach (string dir in pathEnv.Split(Path.PathSeparator))
        {
            string candidate;
            try
            {
                candidate = Path.Combine(dir, "cloudflared.exe");
            }
            catch
            {
                continue; // malformed PATH entry
            }

            if (File.Exists(candidate)) return candidate;
        }

        return null;
    }

    public void Start(int port)
    {
        Stop();

        string? exePath = ResolveCloudflaredPath();
        if (exePath is null)
        {
            CurrentState = TunnelState.Failed("cloudflared.exe topilmadi");
            StateChanged?.Invoke(CurrentState);
            return;
        }

        CurrentState = TunnelState.Starting;
        StateChanged?.Invoke(CurrentState);
        lock (_lock)
        {
            _urlReported = false;
            _pendingUrl = null;
            _edgeRegistered = false;
        }

        var startInfo = new ProcessStartInfo
        {
            FileName = exePath,
            Arguments = $"tunnel --url http://127.0.0.1:{port} --no-autoupdate",
            RedirectStandardError = true,
            RedirectStandardOutput = true,
            UseShellExecute = false,
            CreateNoWindow = true,
        };

        var process = new Process { StartInfo = startInfo, EnableRaisingEvents = true };
        process.ErrorDataReceived += (_, e) => OnLineReceived(e.Data);
        process.OutputDataReceived += (_, e) => OnLineReceived(e.Data);

        try
        {
            process.Start();
        }
        catch (Exception ex)
        {
            process.Dispose();
            CurrentState = TunnelState.Failed(ex.Message);
            StateChanged?.Invoke(CurrentState);
            return;
        }

        _process = process;
        process.BeginErrorReadLine();
        process.BeginOutputReadLine();
    }

    // cloudflared logs this once a connection to Cloudflare's edge is up;
    // before that the printed URL only answers with an error page.
    public static bool IsEdgeRegistrationLine(string line) =>
        line.Contains("Registered tunnel connection", StringComparison.Ordinal);

    // cloudflared quick tunnels print the assigned URL on stderr, framed by
    // a decorative box (see cloudflared's "Your quick Tunnel has been
    // created!" banner) — scan every line rather than assuming a fixed
    // position. stdout and stderr arrive on separate threads, hence the lock.
    private void OnLineReceived(string? line)
    {
        if (line is null) return;

        lock (_lock)
        {
            if (_urlReported || _publishCts is not null) return;

            _pendingUrl ??= TryExtractTunnelUrl(line);
            if (IsEdgeRegistrationLine(line)) _edgeRegistered = true;
            if (_pendingUrl is null || !_edgeRegistered) return;

            _publishCts = new CancellationTokenSource();
            _ = PublishWhenResolvableAsync(_pendingUrl, _generation, _publishCts.Token);
        }
    }

    // Shows the URL only once the name resolves through public DNS, so a
    // viewer never asks its resolver before the record exists (and then
    // gets a cached NXDOMAIN). Gives up waiting after ~60s, or right away
    // when DoH itself is unreachable, and shows the URL anyway.
    private async Task PublishWhenResolvableAsync(string url, int generation, CancellationToken ct)
    {
        string host = new Uri(url).Host;
        DateTime deadline = DateTime.UtcNow.AddSeconds(60);
        int unavailable = 0;
        try
        {
            while (DateTime.UtcNow < deadline)
            {
                var (outcome, _) = await PublicDns.ResolveIPv4Async(host, ct).ConfigureAwait(false);
                if (outcome == PublicDns.Outcome.Resolved) break;
                if (outcome == PublicDns.Outcome.Unavailable && ++unavailable >= 3) break;
                await Task.Delay(1500, ct).ConfigureAwait(false);
            }
        }
        catch (OperationCanceledException)
        {
            return;
        }

        TunnelState state;
        lock (_lock)
        {
            if (generation != _generation || _urlReported || _process is null) return;
            _urlReported = true;
            state = TunnelState.Running(url);
            CurrentState = state;
        }
        StateChanged?.Invoke(state);
    }

    public void Stop()
    {
        lock (_lock)
        {
            _generation++;
            _publishCts?.Cancel();
            _publishCts?.Dispose();
            _publishCts = null;
            _pendingUrl = null;
            _edgeRegistered = false;
            _urlReported = false;
        }
        CurrentState = TunnelState.Idle;

        Process? process = _process;
        _process = null;
        if (process is null) return;

        try
        {
            if (!process.HasExited) process.Kill(entireProcessTree: true);
        }
        catch
        {
            // Already exited or inaccessible; nothing more to do.
        }
        finally
        {
            process.Dispose();
        }
    }
}
