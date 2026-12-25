import Foundation

/// DNS-over-HTTPS lookups against Cloudflare and Google, addressed by IP so
/// the lookup itself never touches the system resolver.
///
/// A fresh `*.trycloudflare.com` name takes ~15-30s to appear in DNS. A
/// viewer that asks its ISP's resolver too early gets NXDOMAIN, which the
/// resolver then caches — the cause of "could not connect" right after a
/// code was shared. The host uses this to wait until the name resolves
/// before showing the code, and the viewer to connect when the system
/// resolver still can't find it.
enum PublicDNS {
    enum Result: Equatable {
        case resolved([String])
        case notFound
        case unavailable
    }

    private static let endpoints = [
        "https://1.1.1.1/dns-query",
        "https://8.8.8.8/resolve",
    ]

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 4
        config.timeoutIntervalForResource = 6
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()

    static func resolveIPv4(_ host: String) async -> Result {
        var anyAnswered = false
        for endpoint in endpoints {
            guard var components = URLComponents(string: endpoint) else { continue }
            components.queryItems = [
                URLQueryItem(name: "name", value: host),
                URLQueryItem(name: "type", value: "A"),
            ]
            guard let url = components.url else { continue }
            var request = URLRequest(url: url)
            request.setValue("application/dns-json", forHTTPHeaderField: "Accept")

            guard let (data, response) = try? await session.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { continue }
            anyAnswered = true
            let addresses = parseAnswers(data)
            if !addresses.isEmpty { return .resolved(addresses) }
        }
        return anyAnswered ? .notFound : .unavailable
    }

    /// Extracts the A-record addresses from a DoH JSON response body.
    static func parseAnswers(_ data: Data) -> [String] {
        struct Response: Decodable {
            struct Answer: Decodable {
                let type: Int
                let data: String
            }
            let Status: Int
            let Answer: [Answer]?
        }
        guard let response = try? JSONDecoder().decode(Response.self, from: data), response.Status == 0 else {
            return []
        }
        return (response.Answer ?? []).filter { $0.type == 1 }.map(\.data)
    }
}
