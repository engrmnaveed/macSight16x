// SPDX-License-Identifier: Apache-2.0

import SightNet
import Testing

private typealias Hello = ClientHelloBuilder

@Suite("ClientHello: records")
struct TLSClientHelloFramingTests {
    static let otherProtocols: [(String, [UInt8])] = [
        ("an HTTP request", Array("GET / HTTP/1.1\r\n".utf8)),
        ("an SSH banner", Array("SSH-2.0-example\r\n".utf8)),
        ("application data", [23, 3, 3, 0, 5, 1, 2, 3, 4, 5]),
        ("an alert", [21, 3, 3, 0, 2, 2, 40]),
        ("an SSL 2 hello", [0x80, 0x2E, 0x01, 0x03, 0x01]),
        ("nothing but zeros", [0, 0, 0, 0, 0, 0]),
    ]

    @Test(arguments: otherProtocols)
    func `another protocol is not TLS after its first byte`(_ what: String, bytes: [UInt8]) {
        #expect(readHello(Array(bytes.prefix(1))) == .notTLS, "\(what)")
        #expect(readHello(bytes) == .notTLS, "\(what)")
    }

    @Test(arguments: [0, 1, 2, 4, 0x7F, 0xFF] as [UInt8])
    func `a handshake record whose version is not 3.x is not TLS after two bytes`(major: UInt8) {
        #expect(readHello([22]) == .needMoreBytes)
        #expect(readHello([22, major]) == .notTLS)
        #expect(readHello([22, 3]) == .needMoreBytes)
    }

    @Test(arguments: [0, 2, 4, 11, 20, 0xFF] as [UInt8])
    func `a handshake that is not a client hello is not TLS after six bytes`(type: UInt8) {
        var bytes = Hello().bytes
        bytes[5] = type
        #expect(readHello(Array(bytes.prefix(5))) == .needMoreBytes)
        #expect(readHello(Array(bytes.prefix(6))) == .notTLS)
        #expect(readHello(bytes) == .notTLS)
    }

    @Test(arguments: [0, 1, 2, 3, 4, 0xFF] as [UInt8])
    func `any record version 3.x starts a hello`(minor: UInt8) {
        var bytes = Hello().bytes
        bytes[2] = minor
        #expect(readHello(bytes).summary?.nameText == "www.example.com")
    }

    @Test func `every prefix of a hello needs more bytes, and the whole is read`() {
        let bytes = Hello.browserLike().bytes
        for length in 0 ..< bytes.count {
            #expect(readHello(Array(bytes.prefix(length))) == .needMoreBytes, "\(length) bytes")
        }
        #expect(readHello(bytes).summary != nil)
    }

    @Test func `an empty record is malformed, and a record longer than 2^14 bytes too`() {
        #expect(readHello([22, 3, 1, 0, 0]) == .malformed(.emptyRecord))
        #expect(readHello([22, 3, 1, 0x40, 0x01]) == .malformed(.recordTooLong))
        #expect(readHello([22, 3, 1, 0xFF, 0xFF]) == .malformed(.recordTooLong))
        #expect(readHello([22, 3, 1, 0x40, 0x00]) == .needMoreBytes)
    }

    static let splits: [[Int]] = [[1], [3], [4], [5], [9], [40], [1, 1, 1, 1], [2, 2, 2], [100, 1], [200]]

    @Test(arguments: splits)
    func `a hello split over several records reads as it does in one`(fragments: [Int]) {
        let hello = Hello.browserLike()
        let whole = readHello(hello.bytes)
        let split = hello.records(fragments: fragments).bytes

        #expect(readHello(split) == whole)
        for length in 0 ..< split.count {
            #expect(readHello(Array(split.prefix(length))) == .needMoreBytes, "\(length) bytes")
        }
    }

    @Test func `a hello in records of one byte each is read while it fits the limit`() {
        var hello = Hello()
        hello.extensions = [.serverName("a.example")]
        hello.sessionID = []
        let size = hello.handshake().count
        let bytes = hello.records(fragments: [Int](repeating: 1, count: size)).bytes
        #expect(bytes.count == 6 * size)
        #expect(readHello(bytes).summary?.nameText == "a.example")
    }

    @Test(arguments: [
        (23 as UInt8, TLSMalformation.recordNotHandshake),
        (21, .recordNotHandshake),
        (20, .recordNotHandshake),
        (0, .recordNotHandshake)
    ])
    func `another record type before the hello is complete is malformed`(type: UInt8, expected: TLSMalformation) {
        var bytes = Hello().records(fragments: [50]).bytes
        let second = 5 + 50
        bytes[second] = type
        #expect(readHello(Array(bytes.prefix(second))) == .needMoreBytes)
        #expect(readHello(Array(bytes.prefix(second + 1))) == .malformed(expected))
        #expect(readHello(bytes) == .malformed(expected))
    }

    @Test func `a later record must be 3.x, not empty and not longer than 2^14 bytes`() {
        let bytes = Hello().records(fragments: [50]).bytes
        let second = 5 + 50
        #expect(readHello(Array(bytes.prefix(second + 1))) == .needMoreBytes)
        #expect(readHello(bytes.setting(4, at: second + 1, width: 1)) == .malformed(.recordVersion))
        #expect(readHello(Array(bytes.setting(4, at: second + 1, width: 1).prefix(second + 2)))
            == .malformed(.recordVersion))
        #expect(readHello(bytes.setting(0, at: second + 3, width: 2)) == .malformed(.emptyRecord))
        #expect(readHello(bytes.setting(16385, at: second + 3, width: 2)) == .malformed(.recordTooLong))
    }

    @Test func `bytes in the hello's last record after the hello are malformed`() {
        let hello = Hello()
        let message = hello.handshake().bytes
        let record = [22, 3, 1] + ByteWriter.encode(message.count + 1, width: 2) + message + [0]
        #expect(readHello(record) == .malformed(.notAlignedWithRecord))
        #expect(readHello(Array(record.prefix(9))) == .malformed(.notAlignedWithRecord))

        let split = hello.records(fragments: [50]).bytes
        let second = 5 + 50
        let longer = split.setting(message.count - 50 + 1, at: second + 3, width: 2) + [0]
        #expect(readHello(longer) == .malformed(.notAlignedWithRecord))
    }

    @Test func `records after a complete hello are never read`() {
        let hello = Hello().bytes
        let expected = readHello(hello)
        #expect(readHello(hello + [23, 3, 3, 0, 4, 1, 2, 3, 4]) == expected)
        #expect(readHello(hello + [0xFF]) == expected)
    }

    /// A hello whose handshake message is exactly `size` bytes, padded with an extension Sight does not read.
    static func hello(handshakeBytes size: Int) -> ClientHelloBuilder {
        var hello = Hello()
        let base = hello.handshake().count + 4
        hello.extensions? += [.other(21, [UInt8](repeating: 0, count: size - base))]
        return hello
    }

    @Test func `a hello that fills one full record is read, and one byte more is too large`() {
        let largest = Self.hello(handshakeBytes: NameSourceLimits.tlsRecordFragmentBytes)
        #expect(largest.handshake().count == 16384)
        #expect(largest.bytes.count == NameSourceLimits.tlsBytesExamined)
        #expect(readHello(largest.bytes).summary?.nameText == "www.example.com")

        let larger = Self.hello(handshakeBytes: 16385)
        let bytes = larger.records(fragments: [16384]).bytes
        #expect(readHello(bytes) == .tooLarge)
        #expect(readHello(Array(bytes.prefix(9))) == .tooLarge)
    }

    @Test func `a hello split into more records than the limit allows for is too large`() {
        let hello = Self.hello(handshakeBytes: 4000)
        let bytes = hello.records(fragments: [Int](repeating: 1, count: 4000)).bytes
        #expect(readHello(bytes) == .tooLarge)
        // Six bytes a record: 2,731 of them are 16,386 bytes, and 2,732 are 16,392.
        let fits = Self.hello(handshakeBytes: 2731)
        #expect(readHello(fits.records(fragments: [Int](repeating: 1, count: 2731)).bytes).summary != nil)
        let over = Self.hello(handshakeBytes: 2732)
        #expect(readHello(over.records(fragments: [Int](repeating: 1, count: 2732)).bytes) == .tooLarge)
    }

    @Test func `a stated hello length of up to 2^24 - 1 is too large as soon as it is read`() {
        for length in [16381, 65535, 0xFFFFFF] {
            var hello = Hello()
            hello.handshakeLength = length
            #expect(readHello(Array(hello.bytes.prefix(9))) == .tooLarge, "\(length)")
        }
    }
}
