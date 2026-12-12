import Foundation

/// RFC 6455 frame decode/encode used by the loopback gateway (text, binary, ping/pong, close, continuation).
public struct WebSocketDecodedFrame: Equatable, Sendable {
    public var fin: Bool
    public var opcode: UInt8
    public var payload: Data

    public init(fin: Bool, opcode: UInt8, payload: Data) {
        self.fin = fin
        self.opcode = opcode
        self.payload = payload
    }

    public var isText: Bool { opcode == 0x1 }
    public var isBinary: Bool { opcode == 0x2 }
    public var isContinuation: Bool { opcode == 0x0 }
    public var isClose: Bool { opcode == 0x8 }
    public var isPing: Bool { opcode == 0x9 }
    public var isPong: Bool { opcode == 0xA }
}

public enum WebSocketFrameCodec {
    public static func decodeNext(from data: inout Data) -> WebSocketDecodedFrame? {
        guard data.count >= 2 else { return nil }
        let b0 = data[data.startIndex]
        let b1 = data[data.startIndex.advanced(by: 1)]
        let fin = (b0 & 0x80) != 0
        let opcode = b0 & 0x0F
        let masked = (b1 & 0x80) != 0
        var length = Int(b1 & 0x7F)
        var headerSize = 2

        if length == 126 {
            guard data.count >= 4 else { return nil }
            let hi = Int(data[data.startIndex.advanced(by: 2)])
            let lo = Int(data[data.startIndex.advanced(by: 3)])
            length = (hi << 8) | lo
            headerSize = 4
        } else if length == 127 {
            guard data.count >= 10 else { return nil }
            var value = 0
            for i in 0 ..< 8 {
                value = (value << 8) | Int(data[data.startIndex.advanced(by: 2 + i)])
            }
            length = value
            headerSize = 10
        }

        let maskSize = masked ? 4 : 0
        let total = headerSize + maskSize + length
        guard data.count >= total else { return nil }

        let headerEnd = data.startIndex.advanced(by: headerSize)
        var mask: [UInt8] = []
        var payloadStart = headerEnd
        if masked {
            mask = Array(data[headerEnd ..< headerEnd.advanced(by: 4)])
            payloadStart = headerEnd.advanced(by: 4)
        }
        var payload = Data(data[payloadStart ..< payloadStart.advanced(by: length)])
        if masked, mask.count == 4 {
            for i in payload.indices {
                let offset = payload.distance(from: payload.startIndex, to: i)
                payload[i] ^= mask[offset % 4]
            }
        }
        data.removeSubrange(data.startIndex ..< data.startIndex.advanced(by: total))
        return WebSocketDecodedFrame(fin: fin, opcode: opcode, payload: payload)
    }

    public static func encode(opcode: UInt8, payload: Data, fin: Bool = true) -> Data {
        var out = Data()
        out.append((fin ? 0x80 : 0x00) | (opcode & 0x0F))
        let count = payload.count
        if count < 126 {
            out.append(UInt8(count))
        } else if count <= 0xFFFF {
            out.append(126)
            out.append(UInt8((count >> 8) & 0xFF))
            out.append(UInt8(count & 0xFF))
        } else {
            out.append(127)
            var n = UInt64(count)
            var bytes = [UInt8](repeating: 0, count: 8)
            for i in (0 ..< 8).reversed() {
                bytes[i] = UInt8(n & 0xFF)
                n >>= 8
            }
            out.append(contentsOf: bytes)
        }
        out.append(payload)
        return out
    }

    public static func encodeText(_ text: String) -> Data {
        encode(opcode: 0x1, payload: Data(text.utf8))
    }

    public static func encodePong(_ payload: Data) -> Data {
        encode(opcode: 0xA, payload: payload)
    }

    public static func encodeClose(code: UInt16 = 1000) -> Data {
        var payload = Data()
        payload.append(UInt8(code >> 8))
        payload.append(UInt8(code & 0xFF))
        return encode(opcode: 0x8, payload: payload)
    }
}

/// Reassembles fragmented text/binary messages.
public struct WebSocketMessageAssembler: Sendable {
    private var buffer = Data()
    private var startOpcode: UInt8?

    public init() {}

    public mutating func push(_ frame: WebSocketDecodedFrame) -> (opcode: UInt8, payload: Data)? {
        if frame.isContinuation {
            guard startOpcode != nil else { return nil }
            buffer.append(frame.payload)
            if frame.fin {
                let opcode = startOpcode ?? 0x1
                let payload = buffer
                buffer = Data()
                startOpcode = nil
                return (opcode, payload)
            }
            return nil
        }
        if frame.fin {
            return (frame.opcode, frame.payload)
        }
        startOpcode = frame.opcode
        buffer = frame.payload
        return nil
    }
}
