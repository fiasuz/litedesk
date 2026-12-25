using System;
using System.Net;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;

namespace LiteDesk.Services;

public enum ClaimResult { Claimed, Taken, Unavailable }

public enum LookupStatus { Found, NotFound, RateLimited, Unavailable }

// Client for the LiteDesk rendezvous Worker (app/rendezvous), which maps a
// 9-digit code to the host's quick tunnel so people can share "482 913 507"
// instead of the whole tunnel name.
public static class Rendezvous
{
    // Without it (null) the short code is off and both sides keep using the
    // long "<code>-<tunnel>" form.
    private const string? DeployedUrl = "https://litedesk-rendezvous.litedesk.workers.dev";

    public static readonly TimeSpan RenewInterval = TimeSpan.FromMinutes(3);

    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(8) };

    public static Uri? BaseUrl
    {
        get
        {
            string? raw = Environment.GetEnvironmentVariable("LITEDESK_RENDEZVOUS_URL") ?? DeployedUrl;
            if (string.IsNullOrWhiteSpace(raw)) return null;
            return Uri.TryCreate(raw.TrimEnd('/') + "/", UriKind.Absolute, out Uri? uri) ? uri : null;
        }
    }

    public static bool IsEnabled => BaseUrl is not null;

    public static string MakeToken() => Convert.ToHexString(RandomNumberGenerator.GetBytes(32)).ToLowerInvariant();

    public static async Task<ClaimResult> ClaimAsync(string code, string tunnelHost, string token)
    {
        Uri? url = CodeUrl(code);
        if (url is null) return ClaimResult.Unavailable;
        string body = JsonSerializer.Serialize(new { tunnel = tunnelHost, token });
        using var request = new HttpRequestMessage(HttpMethod.Put, url)
        {
            Content = new StringContent(body, Encoding.UTF8, "application/json"),
        };
        return await SendAsync(request) switch
        {
            HttpStatusCode.OK => ClaimResult.Claimed,
            HttpStatusCode.Conflict => ClaimResult.Taken,
            _ => ClaimResult.Unavailable,
        };
    }

    public static async Task ReleaseAsync(string code, string token)
    {
        Uri? url = CodeUrl(code);
        if (url is null) return;
        using var request = new HttpRequestMessage(HttpMethod.Delete, url);
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", token);
        await SendAsync(request);
    }

    public static async Task<(LookupStatus Status, string? Host)> LookupAsync(string code)
    {
        Uri? url = CodeUrl(code);
        if (url is null) return (LookupStatus.Unavailable, null);
        try
        {
            using HttpResponseMessage response = await Http.GetAsync(url);
            switch (response.StatusCode)
            {
                case HttpStatusCode.OK:
                    string? host = ParseLookup(await response.Content.ReadAsStringAsync());
                    return host is null ? (LookupStatus.Unavailable, null) : (LookupStatus.Found, host);
                case HttpStatusCode.NotFound:
                    return (LookupStatus.NotFound, null);
                case HttpStatusCode.TooManyRequests:
                    return (LookupStatus.RateLimited, null);
                default:
                    return (LookupStatus.Unavailable, null);
            }
        }
        catch (Exception)
        {
            return (LookupStatus.Unavailable, null);
        }
    }

    public static string? ParseLookup(string json)
    {
        try
        {
            using JsonDocument doc = JsonDocument.Parse(json);
            if (doc.RootElement.TryGetProperty("tunnel", out JsonElement tunnel) &&
                tunnel.GetString() is string host &&
                host.EndsWith(".trycloudflare.com", StringComparison.Ordinal))
            {
                return host;
            }
        }
        catch (JsonException)
        {
        }
        return null;
    }

    private static Uri? CodeUrl(string code) => BaseUrl is Uri b ? new Uri(b, $"v1/codes/{code}") : null;

    private static async Task<HttpStatusCode?> SendAsync(HttpRequestMessage request)
    {
        try
        {
            using HttpResponseMessage response = await Http.SendAsync(request);
            return response.StatusCode;
        }
        catch (Exception)
        {
            return null;
        }
    }
}

public enum ShortCodeState { Off, Claiming, Claimed, Unavailable }

// Holds the host's claim on its 9-digit code at the rendezvous Worker and
// renews it while the tunnel runs. Owned by MainWindow next to Server and
// Tunnel, so the claim survives HomeView being recreated.
public sealed class ShortCodeClaim
{
    private readonly object _lock = new();
    private Timer? _renewTimer;
    private string? _code;
    private string? _tunnelHost;
    private string _token = Rendezvous.MakeToken();
    private int _generation;

    public ShortCodeState State { get; private set; } = ShortCodeState.Off;

    public event Action? StateChanged;

    // Another host holds the code: the caller should start over with new digits.
    public event Action? Taken;

    public void Claim(string code, string tunnelHost)
    {
        int generation;
        string token;
        bool changed;
        lock (_lock)
        {
            if (_code == code && _tunnelHost == tunnelHost && State is ShortCodeState.Claiming or ShortCodeState.Claimed)
            {
                return;
            }
            StopLocked();
            ShortCodeState previous = State;
            if (!Rendezvous.IsEnabled)
            {
                State = ShortCodeState.Off;
                generation = -1;
                token = "";
            }
            else
            {
                _code = code;
                _tunnelHost = tunnelHost;
                _token = token = Rendezvous.MakeToken();
                State = ShortCodeState.Claiming;
                generation = _generation;
            }
            changed = previous != State;
        }
        if (changed) StateChanged?.Invoke();
        if (generation >= 0) _ = RunClaimAsync(code, tunnelHost, token, generation);
    }

    public void Release()
    {
        string? code;
        string token;
        bool wasClaimed;
        bool changed;
        lock (_lock)
        {
            changed = State != ShortCodeState.Off;
            code = _code;
            token = _token;
            wasClaimed = State == ShortCodeState.Claimed;
            StopLocked();
            State = ShortCodeState.Off;
            _code = null;
            _tunnelHost = null;
        }
        if (changed) StateChanged?.Invoke();
        if (wasClaimed && code is not null) _ = Rendezvous.ReleaseAsync(code, token);
    }

    private async Task RunClaimAsync(string code, string tunnelHost, string token, int generation)
    {
        ClaimResult result = await Rendezvous.ClaimAsync(code, tunnelHost, token);
        bool taken = false;
        lock (_lock)
        {
            if (generation != _generation) return;
            switch (result)
            {
                case ClaimResult.Claimed:
                    State = ShortCodeState.Claimed;
                    _renewTimer = new Timer(_ => _ = RenewAsync(code, tunnelHost, token, generation),
                        null, Rendezvous.RenewInterval, Rendezvous.RenewInterval);
                    break;
                case ClaimResult.Taken:
                    taken = true;
                    break;
                default:
                    State = ShortCodeState.Unavailable;
                    break;
            }
        }
        if (taken) Taken?.Invoke();
        else StateChanged?.Invoke();
    }

    private async Task RenewAsync(string code, string tunnelHost, string token, int generation)
    {
        ClaimResult result = await Rendezvous.ClaimAsync(code, tunnelHost, token);
        lock (_lock)
        {
            if (generation != _generation || result != ClaimResult.Taken) return;
        }
        Taken?.Invoke();
    }

    private void StopLocked()
    {
        _generation++;
        _renewTimer?.Dispose();
        _renewTimer = null;
    }
}
