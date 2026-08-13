import XCTest
@testable import GrizzyClawCore

final class WebSocketFrameCodecTests: XCTestCase {
    func testTextRoundTrip() {
        let encoded = WebSocketFrameCodec.encodeText("hello")
        var data = encoded
        let frame = WebSocketFrameCodec.decodeNext(from: &data)
        XCTAssertEqual(frame?.opcode, 0x1)
        XCTAssertEqual(frame?.fin, true)
        XCTAssertEqual(String(data: frame?.payload ?? Data(), encoding: .utf8), "hello")
        XCTAssertTrue(data.isEmpty)
    }

    func testPingPongOpcodes() {
        let ping = WebSocketFrameCodec.encode(opcode: 0x9, payload: Data("abc".utf8))
        var data = ping
        let frame = WebSocketFrameCodec.decodeNext(from: &data)
        XCTAssertTrue(frame?.isPing == true)
        let pong = WebSocketFrameCodec.encodePong(frame?.payload ?? Data())
        var pongData = pong
        XCTAssertTrue(WebSocketFrameCodec.decodeNext(from: &pongData)?.isPong == true)
    }

    func testMaskedClientFrame() {
        let payload = Array("hi".utf8)
        let mask: [UInt8] = [1, 2, 3, 4]
        var masked = payload
        for i in masked.indices { masked[i] ^= mask[i % 4] }
        var raw = Data([0x81, UInt8(0x80 | payload.count)])
        raw.append(contentsOf: mask)
        raw.append(contentsOf: masked)
        var data = raw
        let frame = WebSocketFrameCodec.decodeNext(from: &data)
        XCTAssertEqual(String(data: frame?.payload ?? Data(), encoding: .utf8), "hi")
    }

    func testContinuationAssembler() {
        var assembler = WebSocketMessageAssembler()
        XCTAssertNil(assembler.push(WebSocketDecodedFrame(fin: false, opcode: 0x1, payload: Data("hel".utf8))))
        let complete = assembler.push(WebSocketDecodedFrame(fin: true, opcode: 0x0, payload: Data("lo".utf8)))
        XCTAssertEqual(complete?.opcode, 0x1)
        XCTAssertEqual(String(data: complete?.payload ?? Data(), encoding: .utf8), "hello")
    }
}
