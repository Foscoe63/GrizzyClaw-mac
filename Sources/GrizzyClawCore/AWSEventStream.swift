import Foundation

/// AWS `application/vnd.amazon.eventstream` frames (Bedrock ConverseStream).
public enum AWSEventStream {
    public struct Message: Equatable, Sendable {
        public var headers: [String: String]
        public var payload: Data

        public init(headers: [String: String], payload: Data) {
            self.headers = headers
            self.payload = payload
        }

        public var eventType: String {
            headers[":event-type"] ?? headers["event-type"] ?? ""
        }

        public var messageType: String {
            headers[":message-type"] ?? headers["message-type"] ?? ""
        }

        public var jsonObject: [String: Any]? {
            (try? JSONSerialization.jsonObject(with: payload)) as? [String: Any]
        }
    }

    /// Incremental parser. Feed socket chunks; drain complete messages.
    public final class Parser: @unchecked Sendable {
        private var buffer = Data()

        public init() {}

        public func append(_ data: Data) {
            buffer.append(data)
        }

        public func nextMessage() throws -> Message? {
            guard buffer.count >= 16 else { return nil }
            let totalLen = readUInt32(buffer, offset: 0)
            let headersLen = readUInt32(buffer, offset: 4)
            guard totalLen >= 16, headersLen < totalLen else {
                throw StreamError.invalidPrelude
            }
            let total = Int(totalLen)
            guard buffer.count >= total else { return nil }
            let frame = buffer.prefix(total)
            buffer.removeFirst(total)

            let headersStart = 12
            let headersEnd = headersStart + Int(headersLen)
            guard headersEnd <= frame.count - 4 else { throw StreamError.invalidHeaders }
            let headerBytes = frame.subdata(in: headersStart..<headersEnd)
            let payloadEnd = total - 4
            let payload = frame.subdata(in: headersEnd..<payloadEnd)
            let headers = try parseHeaders(headerBytes)
            return Message(headers: headers, payload: payload)
        }

        public func drain() throws -> [Message] {
            var out: [Message] = []
            while let msg = try nextMessage() {
                out.append(msg)
            }
            return out
        }
    }

    public enum StreamError: Error, LocalizedError, Equatable {
        case invalidPrelude
        case invalidHeaders

        public var errorDescription: String? {
            switch self {
            case .invalidPrelude: return "Invalid AWS event-stream prelude."
            case .invalidHeaders: return "Invalid AWS event-stream headers."
            }
        }
    }

    /// Build a single event-stream message (tests / replay).
    public static func encode(headers: [String: String], payload: Data) -> Data {
        var headerBytes = Data()
        for (name, value) in headers.sorted(by: { $0.key < $1.key }) {
            let nameData = Data(name.utf8)
            headerBytes.append(UInt8(nameData.count))
            headerBytes.append(nameData)
            headerBytes.append(7) // string
            let valueData = Data(value.utf8)
            headerBytes.append(contentsOf: withUnsafeBytes(of: UInt16(valueData.count).bigEndian, Array.init))
            headerBytes.append(valueData)
        }
        var prelude = Data()
        let total = 12 + headerBytes.count + payload.count + 4
        prelude.append(contentsOf: withUnsafeBytes(of: UInt32(total).bigEndian, Array.init))
        prelude.append(contentsOf: withUnsafeBytes(of: UInt32(headerBytes.count).bigEndian, Array.init))
        prelude.append(contentsOf: withUnsafeBytes(of: crc32(prelude).bigEndian, Array.init))
        var frame = prelude
        frame.append(headerBytes)
        frame.append(payload)
        frame.append(contentsOf: withUnsafeBytes(of: crc32(frame).bigEndian, Array.init))
        return frame
    }

    private static func parseHeaders(_ data: Data) throws -> [String: String] {
        var headers: [String: String] = [:]
        var i = 0
        let bytes = [UInt8](data)
        while i < bytes.count {
            let nameLen = Int(bytes[i])
            i += 1
            guard i + nameLen + 1 <= bytes.count else { throw StreamError.invalidHeaders }
            let name = String(bytes: bytes[i..<(i + nameLen)], encoding: .utf8) ?? ""
            i += nameLen
            let type = bytes[i]
            i += 1
            switch type {
            case 0:
                headers[name] = "true"
            case 1:
                headers[name] = "false"
            case 7:
                guard i + 2 <= bytes.count else { throw StreamError.invalidHeaders }
                let valueLen = Int(readUInt16(bytes, offset: i))
                i += 2
                guard i + valueLen <= bytes.count else { throw StreamError.invalidHeaders }
                headers[name] = String(bytes: bytes[i..<(i + valueLen)], encoding: .utf8) ?? ""
                i += valueLen
            case 6:
                guard i + 2 <= bytes.count else { throw StreamError.invalidHeaders }
                let valueLen = Int(readUInt16(bytes, offset: i))
                i += 2 + valueLen
            default:
                throw StreamError.invalidHeaders
            }
        }
        return headers
    }

    private static func readUInt32(_ data: Data, offset: Int) -> UInt32 {
        let bytes = [UInt8](data[offset..<(offset + 4)])
        return (UInt32(bytes[0]) << 24) | (UInt32(bytes[1]) << 16) | (UInt32(bytes[2]) << 8) | UInt32(bytes[3])
    }

    private static func readUInt16(_ bytes: [UInt8], offset: Int) -> UInt16 {
        (UInt16(bytes[offset]) << 8) | UInt16(bytes[offset + 1])
    }

    public static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1
            }
        }
        return crc ^ 0xFFFF_FFFF
    }
}
