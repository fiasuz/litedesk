import XCTest
@testable import LiteDesk

final class ViewerTransportTests: XCTestCase {
    func testMaskedClientFrameRoundTripsThroughServerDecoder() throws {
        let payload = Data(#"{"type":"frame-ack"}"#.utf8)
        let frame = WebSocketFrameEncoder.encode(
            opcode: .text, payload: payload, maskingKey: [0x12, 0x34, 0x56, 0x78])
        let frames = try WebSocketFrameDecoder().feed(frame)
        XCTAssertEqual(frames.count, 1)
        XCTAssertEqual(frames.first?.opcode, .text)
        XCTAssertEqual(frames.first?.payload, payload)
    }

    func testClientDecoderReadsUnmaskedLargeFrameInChunks() throws {
        let payload = Data((0..<300_000).map { UInt8($0 & 0xFF) })
        let frame = WebSocketFrameEncoder.encodeBinary(payload)
        let decoder = WebSocketFrameDecoder(expectsMaskedFrames: false)
        var frames: [WebSocketFrame] = []
        var offset = 0
        while offset < frame.count {
            let end = min(offset + 65_536, frame.count)
            frames += try decoder.feed(frame.subdata(in: offset..<end))
            offset = end
        }
        XCTAssertEqual(frames.count, 1)
        XCTAssertEqual(frames.first?.payload, payload)
    }

    func testClientDecoderReassemblesFragments() throws {
        var bytes = Data([0x02, 0x03]) + Data("abc".utf8)   // binary, FIN=0
        bytes += Data([0x80, 0x02]) + Data("de".utf8)        // continuation, FIN=1
        let frames = try WebSocketFrameDecoder(expectsMaskedFrames: false).feed(bytes)
        XCTAssertEqual(frames.count, 1)
        XCTAssertEqual(frames.first?.opcode, .binary)
        XCTAssertEqual(frames.first?.payload, Data("abcde".utf8))
    }

    func testServerDecoderStillRejectsUnmaskedFrames() {
        XCTAssertThrowsError(try WebSocketFrameDecoder().feed(WebSocketFrameEncoder.encodeText(Data("x".utf8))))
    }

    func testAcceptKeyMatchesRFCExample() {
        XCTAssertEqual(ViewerClient.acceptKey(for: "dGhlIHNhbXBsZSBub25jZQ=="), "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=")
    }

    func testPublicDNSParsesOnlyARecords() {
        let json = #"{"Status":0,"Answer":[{"name":"a","type":5,"data":"b."},{"name":"a","type":1,"data":"104.16.230.132"}]}"#
        XCTAssertEqual(PublicDNS.parseAnswers(Data(json.utf8)), ["104.16.230.132"])
        XCTAssertEqual(PublicDNS.parseAnswers(Data(#"{"Status":3}"#.utf8)), [])
    }

    func testEdgeRegistrationLine() {
        let line = "2026-12-25T05:22:21Z INF Registered tunnel connection connIndex=0 location=dme04 protocol=quic"
        XCTAssertTrue(CloudflaredTunnelManager.containsEdgeRegistration(line))
        XCTAssertFalse(CloudflaredTunnelManager.containsEdgeRegistration("INF Requesting new quick Tunnel"))
    }
}
