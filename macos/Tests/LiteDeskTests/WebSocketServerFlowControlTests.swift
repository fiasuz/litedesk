import XCTest
@testable import LiteDesk

// Frames must not pile up in the connection: once the viewer acknowledges
// frames, no more than two are unacknowledged at a time, and frames
// produced while the link is busy collapse into the newest one.
final class WebSocketServerFlowControlTests: XCTestCase {
    func testAckingViewerNeverHasMoreThanTwoFramesInFlightAndGetsTheNewest() throws {
        let server = WebSocketServer()
        server.screenSizeProvider = { (width: 10, height: 10) }
        let ready = expectation(description: "listening")
        var port: UInt16 = 0
        try server.start(port: 0, password: "pw") { bound in
            port = bound
            ready.fulfill()
        }
        defer { server.stop() }
        wait(for: [ready], timeout: 5)
        XCTAssertNotEqual(port, 0)

        let connected = expectation(description: "connected")
        server.onConnectionRequest = { _ in server.approveConnection() }
        server.onViewerConnected = { connected.fulfill() }

        let task = URLSession(configuration: .default).webSocketTask(with: URL(string: "ws://127.0.0.1:\(port)/")!)
        task.resume()
        defer { task.cancel(with: .normalClosure, reason: nil) }

        let lock = NSLock()
        var frames: [Data] = []
        func receive() {
            task.receive { result in
                guard case .success(let message) = result else { return }
                if case .data(let data) = message {
                    lock.lock(); frames.append(data); lock.unlock()
                }
                receive()
            }
        }
        receive()

        let ack = String(data: try JSONEncoder().encode(FrameAckMessage()), encoding: .utf8)!
        task.send(.string(String(data: try JSONEncoder().encode(AuthMessage(password: "pw")), encoding: .utf8)!)) { _ in }
        wait(for: [connected], timeout: 5)

        // Switch the server into ack mode, then burst ten frames.
        task.send(.string(ack)) { _ in }
        Thread.sleep(forTimeInterval: 0.3)
        for i in 1...10 { server.sendFrame(Data([UInt8(i)])) }

        Thread.sleep(forTimeInterval: 1.0)
        lock.lock(); let beforeAck = frames; lock.unlock()
        XCTAssertGreaterThanOrEqual(beforeAck.count, 1)
        XCTAssertLessThanOrEqual(beforeAck.count, 2, "only two frames may be unacknowledged")

        task.send(.string(ack)) { _ in }
        task.send(.string(ack)) { _ in }
        Thread.sleep(forTimeInterval: 1.0)
        lock.lock(); let afterAck = frames; lock.unlock()
        XCTAssertLessThanOrEqual(afterAck.count, 3)
        XCTAssertEqual(afterAck.last, Data([10]), "the newest frame must be the one that goes out")
    }
}
