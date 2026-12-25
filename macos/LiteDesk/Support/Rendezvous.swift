import Foundation

/// Client for the LiteDesk rendezvous Worker (app/rendezvous), which maps a
/// 9-digit code to the host's quick tunnel so people can share
/// `482 913 507` instead of the whole tunnel name.
enum Rendezvous {
    /// Without it (nil) the short code is off and both sides keep using the
    /// long `<code>-<tunnel>` form.
    private static let deployedURL: String? = "https://litedesk-rendezvous.litedesk.workers.dev"

    static var baseURL: URL? {
        let override = ProcessInfo.processInfo.environment["LITEDESK_RENDEZVOUS_URL"]
        guard let raw = override ?? deployedURL, !raw.isEmpty else { return nil }
        return URL(string: raw)
    }

    static var isEnabled: Bool { baseURL != nil }

    enum ClaimResult: Equatable {
        case claimed, taken, unavailable
    }

    enum LookupResult: Equatable {
        case found(host: String)
        case notFound, rateLimited, unavailable
    }

    /// How often the host renews its claim; the Worker forgets a code ten
    /// minutes after the last renewal.
    static let renewInterval: TimeInterval = 180

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    static func makeToken() -> String {
        (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
    }

    static func claim(code: String, tunnelHost: String, token: String) async -> ClaimResult {
        guard var request = request(for: code) else { return .unavailable }
        request.httpMethod = "PUT"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["tunnel": tunnelHost, "token": token])
        switch await status(of: request) {
        case 200: return .claimed
        case 409: return .taken
        default: return .unavailable
        }
    }

    static func release(code: String, token: String) async {
        guard var request = request(for: code) else { return }
        request.httpMethod = "DELETE"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        _ = await status(of: request)
    }

    static func lookup(code: String) async -> LookupResult {
        guard let request = request(for: code) else { return .unavailable }
        do {
            let (data, response) = try await session.data(for: request)
            switch (response as? HTTPURLResponse)?.statusCode {
            case 200: return parseLookup(data)
            case 404: return .notFound
            case 429: return .rateLimited
            default: return .unavailable
            }
        } catch {
            return .unavailable
        }
    }

    static func parseLookup(_ data: Data) -> LookupResult {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tunnel = object["tunnel"] as? String,
              tunnel.hasSuffix(HostSession.tunnelDomainSuffix) else { return .unavailable }
        return .found(host: tunnel)
    }

    private static func request(for code: String) -> URLRequest? {
        guard let base = baseURL else { return nil }
        var request = URLRequest(url: base.appendingPathComponent("v1/codes/\(code)"))
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        return request
    }

    private static func status(of request: URLRequest) async -> Int? {
        guard let (_, response) = try? await session.data(for: request) else { return nil }
        return (response as? HTTPURLResponse)?.statusCode
    }
}
