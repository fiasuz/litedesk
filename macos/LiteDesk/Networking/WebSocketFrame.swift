import Foundation

// Minimal RFC 6455 frame encode/decode. Deliberately scoped to what this app's
// protocol actually needs: no compression extension, no fragmentation (every
// message here is small/one-shot), text+binary+close+ping/pong opcodes only.
// Kept free of NWConnection so it's testable in isolation.

enum WebSocketOpcode: UInt8 {
    case continuation = 0x0
    case text = 0x1
    case binary = 0x2
    case close = 0x8
    case ping = 0x9
    case pong = 0xA
}

struct WebSocketFrame {
    let opcode: WebSocketOpcode
    let payload: Data
}

enum WebSocketFrameError: Error {
    case protocolError(String)
}

/// Feed raw bytes in as they arrive; get back zero or more complete frames.
/// Buffers incomplete frames across calls.
///
/// The host side decodes client frames, which must be masked and are never
/// fragmented by our viewers. The viewer side (`expectsMaskedFrames: false`)
/// decodes server frames, which arrive unmasked and — having passed through
/// Cloudflare's proxy — may be split into continuation frames, so those are
/// reassembled into one message.
final class WebSocketFrameDecoder {
    private var buffer = Data()
    private let expectsMaskedFrames: Bool
    private var fragmentOpcode: WebSocketOpcode?
    private var fragmentPayload = Data()

    init(expectsMaskedFrames: Bool = true) {
        self.expectsMaskedFrames = expectsMaskedFrames
    }

    func feed(_ data: Data) throws -> [WebSocketFrame] {
        buffer.append(data)
        var frames: [WebSocketFrame] = []
        while true {
            guard let (raw, consumed) = try tryParseFrame(buffer) else { break }
            buffer.removeFirst(consumed)
            if let frame = try assemble(raw) { frames.append(frame) }
        }
        return frames
    }

    private struct RawFrame {
        let fin: Bool
        let opcode: WebSocketOpcode
        let payload: Data
    }

    private func assemble(_ raw: RawFrame) throws -> WebSocketFrame? {
        switch raw.opcode {
        case .continuation:
            guard let opcode = fragmentOpcode else {
                throw WebSocketFrameError.protocolError("continuation without a started message")
            }
            fragmentPayload.append(raw.payload)
            guard raw.fin else { return nil }
            let frame = WebSocketFrame(opcode: opcode, payload: fragmentPayload)
            fragmentOpcode = nil
            fragmentPayload = Data()
            return frame
        case .text where !raw.fin, .binary where !raw.fin:
            fragmentOpcode = raw.opcode
            fragmentPayload = raw.payload
            return nil
        default:
            return WebSocketFrame(opcode: raw.opcode, payload: raw.payload)
        }
    }

    private func tryParseFrame(_ data: Data) throws -> (RawFrame, Int)? {
        let start = data.startIndex
        let count = data.count
        guard count >= 2 else { return nil }

        let byte0 = data[start]
        let byte1 = data[start + 1]

        let fin = (byte0 & 0x80) != 0
        let rsv = byte0 & 0x70
        guard rsv == 0 else { throw WebSocketFrameError.protocolError("RSV bits must be 0 (no extensions supported)") }
        guard fin || !expectsMaskedFrames else { throw WebSocketFrameError.protocolError("fragmented frames are not supported") }
        guard let opcode = WebSocketOpcode(rawValue: byte0 & 0x0F) else {
            throw WebSocketFrameError.protocolError("unknown opcode")
        }

        let masked = (byte1 & 0x80) != 0
        if expectsMaskedFrames, !masked { throw WebSocketFrameError.protocolError("client frames must be masked") }

        let lengthIndicator = Int(byte1 & 0x7F)
        var offset = start + 2
        var payloadLength: Int

        if lengthIndicator == 126 {
            guard data.endIndex - offset >= 2 else { return nil }
            payloadLength = (Int(data[offset]) << 8) | Int(data[offset + 1])
            offset += 2
        } else if lengthIndicator == 127 {
            guard data.endIndex - offset >= 8 else { return nil }
            var length: UInt64 = 0
            for i in 0..<8 { length = (length << 8) | UInt64(data[offset + i]) }
            payloadLength = Int(length)
            offset += 8
        } else {
            payloadLength = lengthIndicator
        }

        var maskKey: [UInt8]?
        if masked {
            guard data.endIndex - offset >= 4 else { return nil }
            maskKey = [data[offset], data[offset + 1], data[offset + 2], data[offset + 3]]
            offset += 4
        }

        guard data.endIndex - offset >= payloadLength else { return nil }
        var payload = Data(data[offset..<(offset + payloadLength)])
        if let maskKey {
            WebSocketFrameEncoder.applyMask(maskKey, to: &payload)
        }
        offset += payloadLength

        let consumed = offset - start
        return (RawFrame(fin: fin, opcode: opcode, payload: payload), consumed)
    }
}

enum WebSocketFrameEncoder {
    // Server->client frames must NOT be masked; client->server frames must
    // be (pass a `maskingKey`).
    static func encode(opcode: WebSocketOpcode, payload: Data, maskingKey: [UInt8]? = nil) -> Data {
        var frame = Data()
        frame.append(0x80 | opcode.rawValue) // FIN = 1

        let maskBit: UInt8 = maskingKey == nil ? 0 : 0x80
        let length = payload.count
        if length <= 125 {
            frame.append(maskBit | UInt8(length))
        } else if length <= 0xFFFF {
            frame.append(maskBit | 126)
            frame.append(UInt8((length >> 8) & 0xFF))
            frame.append(UInt8(length & 0xFF))
        } else {
            frame.append(maskBit | 127)
            for shift in stride(from: 56, through: 0, by: -8) {
                frame.append(UInt8((UInt64(length) >> shift) & 0xFF))
            }
        }

        if let maskingKey {
            frame.append(contentsOf: maskingKey)
            var masked = payload
            applyMask(maskingKey, to: &masked)
            frame.append(masked)
        } else {
            frame.append(payload)
        }
        return frame
    }

    static func randomMaskingKey() -> [UInt8] {
        (0..<4).map { _ in UInt8.random(in: 0...255) }
    }

    static func applyMask(_ key: [UInt8], to data: inout Data) {
        data.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
            for i in 0..<bytes.count {
                bytes[i] ^= key[i & 3]
            }
        }
    }

    static func encodeText(_ data: Data) -> Data {
        encode(opcode: .text, payload: data)
    }

    static func encodeBinary(_ data: Data) -> Data {
        encode(opcode: .binary, payload: data)
    }

    static func encodeClose(code: UInt16, reason: String) -> Data {
        var payload = Data()
        payload.append(UInt8((code >> 8) & 0xFF))
        payload.append(UInt8(code & 0xFF))
        payload.append(reason.data(using: .utf8) ?? Data())
        return encode(opcode: .close, payload: payload)
    }
}
