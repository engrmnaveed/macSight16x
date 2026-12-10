// SPDX-License-Identifier: Apache-2.0

/// Why reading a ClientHello stopped before it gave a summary.
enum TLSStop: Error, Equatable {
    case notTLS
    case needMoreBytes(atLeast: Int)
    case tooLarge
    case malformed(TLSMalformation)
}

/// Reads a TLS ClientHello from the first bytes a program sent on a TCP connection.
///
/// It decides "not TLS" as soon as the bytes allow: the first byte is not a handshake record, the second is not a
/// 3.x version, or the first handshake byte is not a client hello. It puts a ClientHello split over several
/// handshake records back together, up to `NameSourceLimits.tlsBytesExamined` bytes. Every answer but
/// `needMoreBytes` depends only on bytes already read, so more bytes never change it. `needMoreBytes` says how many
/// more bytes the hello needs at least, so that a caller that reads again from the start waits for them.
public enum TLSClientHelloParser {
    /// ContentType handshake (RFC 8446 §5.1).
    static let handshakeRecord: UInt8 = 22
    /// HandshakeType client_hello (RFC 8446 §4).
    static let clientHello: UInt8 = 1
    /// A record header: type, legacy_record_version and a two-byte length (RFC 8446 §5.1).
    static let recordHeaderBytes = 5
    /// A handshake header: msg_type and a three-byte length (RFC 8446 §4).
    static let handshakeHeaderBytes = 4
    /// The shortest handshake message a ClientHello can be: its header and its fixed fields.
    static let shortestMessageBytes = handshakeHeaderBytes + TLSClientHelloBody.fixedBytes

    /// Reads the first bytes of a connection, which may not hold all of the ClientHello yet.
    public static func parse(_ firstBytes: Span<UInt8>) -> TLSClientHelloReading {
        do throws(TLSStop) {
            let message = try handshakeMessage(firstBytes)
            let body = message.span.extracting(handshakeHeaderBytes ..< message.count)
            return try .clientHello(TLSClientHelloBody.summary(of: body))
        } catch {
            switch error {
            case .notTLS: return .notTLS
            case let .needMoreBytes(count): return .needMoreBytes(atLeast: count)
            case .tooLarge: return .tooLarge
            case let .malformed(reason): return .malformed(reason)
            }
        }
    }

    /// Puts the ClientHello's handshake message together from its records, header included.
    ///
    /// The message must end where a record ends (RFC 8446 §5.1: a ClientHello is aligned with a record boundary).
    /// The bytes examined, record headers included, may not pass `NameSourceLimits.tlsBytesExamined`: each check
    /// compares the fewest bytes the hello could still need with that limit, so it gives the same answer whatever
    /// follows. What is copied is bounded by the limit too, and is dropped when the reading ends.
    ///
    /// When the bytes end before the message does, it says how many more the message needs at least, from the lengths
    /// that have wholly arrived. Every term of that count is at most the bytes read or a stated length, far from
    /// `Int`'s limits, so it cannot overflow.
    static func handshakeMessage(_ bytes: Span<UInt8>) throws(TLSStop) -> [UInt8] {
        var message: [UInt8] = []
        var total: Int?
        var position = 0
        while true {
            let before = message.count
            guard let fragment = try recordLength(bytes, at: position) else {
                // The record's header has not all arrived. At best this record carries the rest of the message.
                let headerMissing = recordHeaderBytes - (bytes.count - position)
                throw .needMoreBytes(atLeast: fewestMessageBytes(total, holding: before) - before + headerMissing)
            }
            let start = position + recordHeaderBytes
            if let total {
                try checkFragment(start: start, length: fragment, before: before, total: total)
            }
            let available = min(fragment, bytes.count - start)
            // The message ends where a record ends, so a record that has not all arrived cannot finish it: from such
            // a record only what the handshake header still lacks is copied.
            let copied = available == fragment ? available : min(available, max(0, handshakeHeaderBytes - before))
            for index in start ..< start + copied {
                message.append(bytes[index])
            }
            if total == nil, let length = try messageLength(message) {
                total = length
                try checkFragment(start: start, length: fragment, before: before, total: length)
            }
            if message.count == total {
                return message
            }
            guard available == fragment else {
                // The record has not all arrived. What it still lacks comes first; if the message is longer than
                // the records so far with this one, at least one more record header comes before the rest.
                let end = before + fragment
                let fewest = fewestMessageBytes(total, holding: end)
                let nextHeader = fewest > end ? recordHeaderBytes : 0
                throw .needMoreBytes(atLeast: fewest - (before + available) + nextHeader)
            }
            position = start + fragment
        }
    }

    /// Reads a record header at `position` and gives its length, or nil if the header has not all arrived. A first
    /// record that is not a 3.x handshake record, or whose first byte is not a client hello, is not TLS; a later
    /// record that is not a 3.x handshake record is malformed (RFC 8446 §5.1: handshake messages are not interleaved
    /// with other records). RFC 8446 §5.1 also says a receiver ignores the record version; only its major version is
    /// read here, so a later record whose major version is not 3 is malformed. The result is no name, never a false
    /// one.
    private static func recordLength(_ bytes: Span<UInt8>, at position: Int) throws(TLSStop) -> Int? {
        let isFirst = position == 0
        let left = bytes.count - position
        guard left >= 1 else { return nil }
        guard bytes[position] == handshakeRecord else { throw isFirst ? .notTLS : .malformed(.recordNotHandshake) }
        guard left >= 2 else { return nil }
        guard bytes[position + 1] == 3 else { throw isFirst ? .notTLS : .malformed(.recordVersion) }
        guard left >= recordHeaderBytes else { return nil }
        let length = Int(bytes[position + 3]) << 8 | Int(bytes[position + 4])
        // Zero-length handshake fragments must not be sent, and no record is longer than 2^14 bytes (§5.1).
        guard length > 0 else { throw .malformed(.emptyRecord) }
        guard length <= NameSourceLimits.tlsRecordFragmentBytes else { throw .malformed(.recordTooLong) }
        if isFirst, left > recordHeaderBytes, bytes[position + recordHeaderBytes] != clientHello {
            throw .notTLS
        }
        return length
    }

    /// The handshake message's whole length, header included, once its header has arrived.
    private static func messageLength(_ message: [UInt8]) throws(TLSStop) -> Int? {
        guard message.count >= handshakeHeaderBytes else { return nil }
        let length = Int(message[1]) << 16 | Int(message[2]) << 8 | Int(message[3])
        guard length >= TLSClientHelloBody.fixedBytes else { throw .malformed(.helloTooShort) }
        return handshakeHeaderBytes + length
    }

    /// The fewest bytes the handshake message can take, header included: its stated length once its header has
    /// arrived. Before that, the shortest a ClientHello can be, or the `records` bytes of the records whose length has
    /// arrived, whichever is more: the message ends where a record ends, so it holds all of them.
    private static func fewestMessageBytes(_ total: Int?, holding records: Int) -> Int {
        total ?? max(shortestMessageBytes, records)
    }

    /// Checks a record that carries part of a message of `total` bytes, of which `before` came in earlier records.
    private static func checkFragment(start: Int, length: Int, before: Int, total: Int) throws(TLSStop) {
        guard before + length <= total else { throw .malformed(.notAlignedWithRecord) }
        guard start + (total - before) <= NameSourceLimits.tlsBytesExamined else { throw .tooLarge }
    }
}
