// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// The name rule, written again here so the parsers are held to it from outside.
enum NameRuleReference {
    static func isUsable(_ text: String, finalDot: Bool) -> Bool {
        var bytes = Array(text.utf8)
        if finalDot, bytes.last == UInt8(ascii: ".") {
            bytes.removeLast()
        }
        guard !bytes.isEmpty, bytes.count <= NameSourceLimits.nameTextBytes else { return false }
        let labels = bytes.split(separator: UInt8(ascii: "."), omittingEmptySubsequences: false)
        return labels.allSatisfy { label in
            !label.isEmpty && label.count <= NameSourceLimits.labelBytes && label.allSatisfy(isNameByte)
        }
    }

    static func isNameByte(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "a") ... UInt8(ascii: "z"), UInt8(ascii: "0") ... UInt8(ascii: "9"),
             UInt8(ascii: "-"), UInt8(ascii: "_"): true
        default: false
        }
    }
}

/// Checks that reading `bytes` inside a larger buffer, as a span of the middle, gives the same answer: the
/// parser reads only its own span.
func readsOnlyItsSpan<Reading: Equatable>(
    _ bytes: [UInt8],
    _ reading: Reading,
    using random: inout FuzzRandom,
    _ parse: (Span<UInt8>) -> Reading
) -> Bool {
    let before = random.below(4)
    let padded = [UInt8](repeating: 0xC0, count: before) + bytes + [UInt8](repeating: 0x16, count: 1 + random.below(4))
    let span = padded.span.extracting(before ..< before + bytes.count)
    return parse(span) == reading
}

enum DNSFuzzInput {
    static let corpus = NameSourceCorpus.dns.map(\.layout)
    static let donors = corpus.map(\.bytes)

    static func make(seed: UInt64) -> (bytes: [UInt8], isMutated: Bool) {
        var random = FuzzRandom(state: seed)
        guard random.chance(90) else {
            // Random bytes, half of them behind a header that asks one question, so they get past the header.
            var bytes = random.bytes(random.below(300))
            if random.chance(50) {
                bytes = [0x12, 0x34, 0x81, 0x80, 0, 1, 0, UInt8(random.below(4)), 0, 0, 0, 0] + bytes
            }
            return (bytes, false)
        }
        let layout = corpus[random.below(corpus.count)]
        var bytes = layout.bytes
        // Most changes go to the answer section, past the header and question that every message shares.
        let focus = random.chance(75) ? layout.owners.first ?? 0 : 0
        for _ in 0 ..< 1 + random.below(3) {
            if random.chance(15), !bytes.isEmpty {
                // A compression pointer somewhere, to anywhere in the message.
                let place = random.below(bytes.count)
                let pointer = DNSMessageBuilder.pointer(random.below(bytes.count + 4) & 0x3FFF)
                bytes.replaceSubrange(place ..< min(bytes.count, place + 2), with: pointer)
            } else {
                Mutator.mutate(
                    &bytes,
                    fields: layout.writer.lengthFields,
                    donors: donors,
                    focus: focus,
                    using: &random
                )
            }
        }
        return (bytes, true)
    }

    static func outcome(_ reading: DNSAnswerReading) -> String {
        switch reading {
        case let .answer(answer): answer.addresses.isEmpty ? "answer without addresses" : "answer with addresses"
        case let .notUsed(reason): "notUsed.\(reason.rawValue)"
        case let .malformed(reason): "malformed.\(reason.rawValue)"
        }
    }

    /// How deep the parser got. It passed the header and question if the same bytes with no answer records stated
    /// read as an answer, and so went on to the records if the message states any.
    static func depth(_ bytes: [UInt8], _ reading: DNSAnswerReading) -> Int {
        guard bytes.count >= DNSMessageBuilder.headerBytes, bytes[6] != 0 || bytes[7] != 0,
              readDNS(bytes.setting(0, at: 6, width: 2)).answer != nil else { return 0 }
        guard let answer = reading.answer, answer.recordsExamined > 0 else { return 1 }
        return 2
    }

    static func problem(with reading: DNSAnswerReading, of bytes: [UInt8]) -> String? {
        guard readDNS(bytes) == reading else { return "not the same twice" }
        var random = FuzzRandom(state: UInt64(bytes.count))
        guard readsOnlyItsSpan(bytes, reading, using: &random, DNSAnswerParser.parse) else {
            return "not the same inside a larger buffer"
        }
        guard case let .answer(answer) = reading else { return nil }
        if !NameRuleReference.isUsable(answer.askedName.untrusted, finalDot: false) {
            return "the asked name breaks the name rule"
        }
        if answer.addresses.count > NameSourceLimits.dnsAddresses
            || Set(answer.addressList).count != answer.addresses.count
        {
            return "too many or repeated addresses"
        }
        if answer.aliasLinks > NameSourceLimits.dnsAliasLinks
            || answer.recordsExamined > NameSourceLimits.dnsRecordsExamined
            || answer.recordsSkipped > answer.recordsExamined || answer.recordsSkipped < 0
        {
            return "a count past its limit"
        }
        if answer.addresses.contains(where: { $0.timeToLive > 0x7FFF_FFFF }) {
            return "a time to live with its top bit set"
        }
        return nil
    }
}

enum TLSFuzzInput {
    static let corpus = NameSourceCorpus.tls.map(\.writer)
    static let handshakes = NameSourceCorpus.hellos.map { $0.hello.handshake() }
    static let donors = corpus.map(\.bytes)

    static func make(using random: inout FuzzRandom) -> (bytes: [UInt8], isMutated: Bool) {
        switch random.below(10) {
        case 0:
            // Random bytes, half of them behind the start of a handshake record and a client hello.
            var bytes = random.bytes(random.below(300))
            if random.chance(50) {
                bytes = [22, 3, 1, UInt8(bytes.count >> 8), UInt8(bytes.count & 0xFF), 1] + bytes
            }
            return (bytes, false)
        case 1, 2:
            // A valid hello in records of random sizes, sometimes changed after.
            let handshake = handshakes[random.below(handshakes.count)]
            var bytes = fragment(handshake.bytes, using: &random)
            if random.chance(70) {
                Mutator.mutate(&bytes, fields: [], donors: donors, using: &random)
            }
            return (bytes, true)
        default:
            let writer = corpus[random.below(corpus.count)]
            var bytes = writer.bytes
            for _ in 0 ..< 1 + random.below(3) {
                Mutator.mutate(&bytes, fields: writer.lengthFields, donors: donors, using: &random)
            }
            return (bytes, true)
        }
    }

    static func fragment(_ message: [UInt8], using random: inout FuzzRandom) -> [UInt8] {
        var bytes: [UInt8] = []
        var start = 0
        while start < message.count {
            let size = random.chance(30) ? 1 + random.below(4) : 1 + random.below(600)
            let end = min(message.count, start + size)
            bytes += [22, 3, 3] + ByteWriter.encode(end - start, width: 2) + message[start ..< end]
            start = end
        }
        return bytes
    }

    static func outcome(_ reading: TLSClientHelloReading) -> String {
        switch reading {
        case .notTLS: "notTLS"
        case .needMoreBytes: "needMoreBytes"
        case .tooLarge: "tooLarge"
        case let .clientHello(summary): summary.serverName == nil ? "hello without a name" : "hello with a name"
        case let .malformed(reason): "malformed.\(reason.rawValue)"
        }
    }

    /// How deep the parser got: past the records into the body, then into the extensions.
    static func depth(_ reading: TLSClientHelloReading) -> Int {
        switch reading {
        case .clientHello, .malformed(.extensionsBlock), .malformed(.extensionData), .malformed(.repeatedExtension),
             .malformed(.serverName), .malformed(.applicationProtocols), .malformed(.supportedVersions),
             .malformed(.encryptedClientHello): 2
        case .malformed(.sessionID), .malformed(.cipherSuites), .malformed(.compressionMethods): 1
        default: 0
        }
    }

    static func problem(
        with reading: TLSClientHelloReading,
        of bytes: [UInt8],
        using random: inout FuzzRandom
    ) -> String? {
        guard readHello(bytes) == reading else { return "not the same twice" }
        guard readsOnlyItsSpan(bytes, reading, using: &random, TLSClientHelloParser.parse) else {
            return "not the same inside a larger buffer"
        }
        // A definite answer never changes when more bytes arrive: check a few cuts, shortest first.
        let cuts = (0 ..< 3).map { _ in random.below(bytes.count + 1) }.sorted() + [bytes.count]
        var settled: TLSClientHelloReading?
        for cut in cuts {
            let early = readHello(Array(bytes.prefix(cut)))
            if let settled, early != settled {
                return "\(settled) became \(early) at \(cut) bytes"
            }
            if early.isDefinite {
                settled = early
            }
        }
        guard case let .clientHello(summary) = reading else { return nil }
        return problem(with: summary)
    }

    /// What is wrong with the counts from `cut` bytes on, if anything. A caller that starts there and waits each time
    /// for the count is asked for at least one byte each time, never for more than
    /// `TLSClientHelloCountTests.countPastLimit` past the limit, and reads at most 60 times. When the answer for the
    /// whole input was read from a whole handshake message, the caller comes to rest exactly where that answer first
    /// comes: never past it, and never past the input's end.
    static func countProblem(
        _ bytes: [UInt8],
        from cut: Int,
        whole: TLSClientHelloReading
    ) -> (problem: String?, readings: Int) {
        let start = min(cut, bytes.count)
        var have = start
        var readings = 0
        while true {
            let reading = readHello(bytes, prefix: have)
            readings += 1
            guard let count = reading.moreBytesNeeded else {
                if whole.comesFromWholeMessage, have > start, readHello(bytes, prefix: have - 1).isDefinite {
                    return ("the counts from \(cut) bytes went past where \(whole) first comes, to \(have)", readings)
                }
                return (nil, readings)
            }
            if count < 1 {
                return ("asks for \(count) more bytes at \(have)", readings)
            }
            if have + count > NameSourceLimits.tlsBytesExamined + TLSClientHelloCountTests.countPastLimit {
                return ("asks for \(count) more bytes at \(have), past the limit", readings)
            }
            if readings > 60 {
                return ("more than 60 readings from \(cut) bytes", readings)
            }
            have += count
            if have > bytes.count {
                let problem = "the counts from \(cut) bytes went past the end, where \(whole) comes"
                return (whole.comesFromWholeMessage ? problem : nil, readings)
            }
        }
    }

    /// What is wrong with a summary, if anything: a name or protocol that should not have left the parser.
    static func problem(with summary: TLSClientHelloSummary) -> String? {
        if let name = summary.serverName?.untrusted, !NameRuleReference.isUsable(name, finalDot: true) {
            return "the server name breaks the name rule"
        }
        if summary.serverName != nil, summary.hasUnusableServerName {
            return "a name given and counted as unusable"
        }
        if summary.applicationProtocols.count > NameSourceLimits.tlsProtocolNamesKept
            || summary.protocolTexts.contains(where: { $0.isEmpty || $0.utf8.contains { $0 < 0x21 || $0 > 0x7E } })
        {
            return "a protocol name kept that should not be"
        }
        return nil
    }
}
