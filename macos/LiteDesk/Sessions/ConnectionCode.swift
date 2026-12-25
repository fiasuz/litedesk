import Foundation

/// The code one side sends the other. Normally the short form, nine digits
/// shown as `482 913 507`, which the rendezvous Worker turns into the host's
/// tunnel. When the Worker can't be reached the host shows the long form
/// instead, `"<digits>-<tunnel subdomain>"` (the `.trycloudflare.com` suffix
/// left off), which needs no lookup. Either way the digits are the password.
enum ConnectionCode {
    enum Parsed: Equatable {
        case short(code: String)
        case direct(host: String, pin: String)
    }

    // Matched anywhere in the text, so a whole pasted share message, a link,
    // quotes or line breaks around the code all work.
    private static let longPattern = try! NSRegularExpression(
        pattern: #"(?<![0-9])([0-9]{3} ?[0-9]{3}(?: ?[0-9]{3})?)-([a-z0-9]+(?:-[a-z0-9]+)*)(?:\.trycloudflare\.com)?"#,
        options: [.caseInsensitive]
    )
    private static let shortPattern = try! NSRegularExpression(
        pattern: #"(?<![0-9])([1-9][0-9]{2})[ \-.]?([0-9]{3})[ \-.]?([0-9]{3})(?![0-9]|-[a-z0-9])"#,
        options: [.caseInsensitive]
    )

    /// The code found in `text`, cleaned up for display, or nil.
    static func extract(from text: String) -> String? {
        let range = NSRange(text.startIndex..., in: text)
        if let match = longPattern.firstMatch(in: text, range: range),
           let pin = Range(match.range(at: 1), in: text),
           let sub = Range(match.range(at: 2), in: text) {
            return "\(text[pin].replacingOccurrences(of: " ", with: ""))-\(text[sub].lowercased())"
        }
        if let match = shortPattern.firstMatch(in: text, range: range) {
            let groups = (1...3).compactMap { Range(match.range(at: $0), in: text).map { String(text[$0]) } }
            return groups.count == 3 ? groups.joined(separator: " ") : nil
        }
        return nil
    }

    static func parse(_ text: String) -> Parsed? {
        guard let code = extract(from: text) else { return nil }
        if let dash = code.firstIndex(of: "-") {
            let pin = String(code[..<dash])
            let subdomain = String(code[code.index(after: dash)...])
            return .direct(host: subdomain + HostSession.tunnelDomainSuffix, pin: pin)
        }
        return .short(code: code.replacingOccurrences(of: " ", with: ""))
    }

    /// `482913507` → `482 913 507`.
    static func formatShort(_ digits: String) -> String {
        guard digits.count == 9 else { return digits }
        let chars = Array(digits)
        return "\(String(chars[0..<3])) \(String(chars[3..<6])) \(String(chars[6..<9]))"
    }

    static func generateDigits() -> String {
        String(Int.random(in: 100_000_000...999_999_999))
    }
}
