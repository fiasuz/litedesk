import XCTest
@testable import LiteDesk

final class ConnectionCodeTests: XCTestCase {
    func testPlainCode() {
        XCTAssertEqual(ConnectionCode.extract(from: "123456-flip-jerry-notified"), "123456-flip-jerry-notified")
        XCTAssertEqual(ConnectionCode.extract(from: "482913507-flip-jerry"), "482913507-flip-jerry")
    }

    func testCodeInsidePastedMessageAndWhitespace() {
        let pasted = "  LiteDesk ulanish manzili:\n«482913-salad-settings-mid»\n"
        XCTAssertEqual(ConnectionCode.extract(from: pasted), "482913-salad-settings-mid")
    }

    func testFullHostAndUppercase() {
        let parsed = ConnectionCode.parse("123456-Flip-Jerry.trycloudflare.com/")
        XCTAssertEqual(parsed, .direct(host: "flip-jerry.trycloudflare.com", pin: "123456"))
    }

    func testRejectsWithoutPin() {
        XCTAssertNil(ConnectionCode.extract(from: "https://flip-jerry.trycloudflare.com"))
        XCTAssertNil(ConnectionCode.extract(from: "1234567-abc"))
    }

    func testShortCodeInAnyLayout() {
        for text in ["482913507", "482 913 507", "482-913-507", "Kod: 482 913 507.", "482.913.507"] {
            XCTAssertEqual(ConnectionCode.extract(from: text), "482 913 507", text)
            XCTAssertEqual(ConnectionCode.parse(text), .short(code: "482913507"), text)
        }
    }

    func testShortCodeRejectsWrongLength() {
        XCTAssertNil(ConnectionCode.parse("48291350"))
        XCTAssertNil(ConnectionCode.parse("4829135071"))
        XCTAssertNil(ConnectionCode.parse("082913507"))
    }

    func testTypingLongCodeAfterSpacedDigitsStillParses() {
        XCTAssertEqual(ConnectionCode.extract(from: "482 913 507-f"), "482913507-f")
        XCTAssertEqual(ConnectionCode.parse("482 913 507-flip-jerry"),
                       .direct(host: "flip-jerry.trycloudflare.com", pin: "482913507"))
    }

    func testFormatShort() {
        XCTAssertEqual(ConnectionCode.formatShort("482913507"), "482 913 507")
        let digits = ConnectionCode.generateDigits()
        XCTAssertEqual(digits.count, 9)
        XCTAssertEqual(ConnectionCode.parse(digits), .short(code: digits))
    }

    func testRendezvousLookupParsing() {
        XCTAssertEqual(Rendezvous.parseLookup(Data(#"{"tunnel":"flip-jerry.trycloudflare.com"}"#.utf8)),
                       .found(host: "flip-jerry.trycloudflare.com"))
        XCTAssertEqual(Rendezvous.parseLookup(Data(#"{"tunnel":"evil.example.com"}"#.utf8)), .unavailable)
        XCTAssertEqual(Rendezvous.parseLookup(Data("nope".utf8)), .unavailable)
    }
}
