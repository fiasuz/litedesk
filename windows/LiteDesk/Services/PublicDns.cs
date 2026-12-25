using System.Net;
using System.Net.Http;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;

namespace LiteDesk.Services;

// DNS-over-HTTPS lookups against Cloudflare and Google, addressed by IP so
// the lookup itself never goes through the system resolver.
//
// A fresh *.trycloudflare.com name takes ~15-30s to appear in DNS. A viewer
// that asks the system resolver too early gets NXDOMAIN, which Windows' DNS
// client and the ISP resolver then cache — the "Unable to connect to the
// remote server" right after a code was shared. The host uses this to wait
// until the name resolves before showing the code, the viewer to connect
// while the system resolver still can't find it.
public static class PublicDns
{
    public enum Outcome { Resolved, NotFound, Unavailable }

    private static readonly string[] Endpoints =
    {
        "https://1.1.1.1/dns-query",
        "https://8.8.8.8/resolve",
    };

    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(4) };

    public static async Task<(Outcome Outcome, IPAddress[] Addresses)> ResolveIPv4Async(string host, CancellationToken ct = default)
    {
        bool anyAnswered = false;
        foreach (string endpoint in Endpoints)
        {
            try
            {
                using var request = new HttpRequestMessage(HttpMethod.Get, $"{endpoint}?name={Uri.EscapeDataString(host)}&type=A");
                request.Headers.TryAddWithoutValidation("Accept", "application/dns-json");
                using HttpResponseMessage response = await Http.SendAsync(request, ct).ConfigureAwait(false);
                if (!response.IsSuccessStatusCode) continue;

                string body = await response.Content.ReadAsStringAsync(ct).ConfigureAwait(false);
                anyAnswered = true;
                IPAddress[] addresses = ParseAnswers(body);
                if (addresses.Length > 0) return (Outcome.Resolved, addresses);
            }
            catch (Exception ex) when (ex is HttpRequestException or TaskCanceledException or JsonException)
            {
                if (ct.IsCancellationRequested) throw;
            }
        }
        return (anyAnswered ? Outcome.NotFound : Outcome.Unavailable, Array.Empty<IPAddress>());
    }

    // Extracts the A-record addresses from a DoH JSON response body.
    public static IPAddress[] ParseAnswers(string json)
    {
        using JsonDocument doc = JsonDocument.Parse(json);
        JsonElement root = doc.RootElement;
        if (!root.TryGetProperty("Status", out JsonElement status) || status.GetInt32() != 0) return Array.Empty<IPAddress>();
        if (!root.TryGetProperty("Answer", out JsonElement answers) || answers.ValueKind != JsonValueKind.Array) return Array.Empty<IPAddress>();

        var result = new List<IPAddress>();
        foreach (JsonElement answer in answers.EnumerateArray())
        {
            if (answer.TryGetProperty("type", out JsonElement type) && type.GetInt32() == 1 &&
                answer.TryGetProperty("data", out JsonElement data) &&
                IPAddress.TryParse(data.GetString(), out IPAddress? ip))
            {
                result.Add(ip);
            }
        }
        return result.ToArray();
    }
}
