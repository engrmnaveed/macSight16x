// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightNet
import Testing

/// How many more bytes a reading that needs more asks for (`TLSClientHelloReading.needMoreBytes(atLeast:)`).
///
/// The count is sound: with fewer bytes no hello can be whole. It is the fewest the lengths that have wholly arrived
/// allow: a hello of exactly that many more bytes can be built after every prefix where no length has partly
/// arrived. And a caller that waits for it each time reads a hello again only a few dozen times.
@Suite("ClientHello: how many more bytes")
struct TLSClientHelloCountTests {
    /// Splits around the shortest message (45 bytes), the four-byte handshake header and the five-byte record header.
    static let splits: [[Int]] = [
        [1], [2], [3], [4], [5], [40], [44], [45], [46], [1, 1, 1, 1], [2, 1], [3, 2], [1, 2, 1], [100, 1], [7, 30],
        [Int](repeating: 1, count: 60), [Int](repeating: 7, count: 30), [300, 300],
    ]

    /// The shortest hello there can be: no session id, one cipher suite, one compression method and no extensions, a
    /// 45-byte message. A count one byte too high is caught by it, where longer hellos leave room.
    static let shortest: ClientHelloBuilder = {
        var hello = ClientHelloBuilder()
        hello.extensions = nil
        hello.sessionID = []
        hello.cipherSuites = [0x1301]
        return hello
    }()

    /// Every hello the corpus builds, and the shortest, in one record and split in each of `splits`.
    static let layouts: [HelloInRecords] = (NameSourceCorpus.hellos + [("shortest", shortest)]).flatMap { name, hello in
        [HelloInRecords(name, hello)] + splits.map { HelloInRecords("\(name) in \($0)", hello, fragments: $0) }
    }

    /// The largest hellos that fit the limit: one full record, one byte less in two records, and as many one-byte
    /// records as fit.
    static let largest: [HelloInRecords] = {
        let full = TLSClientHelloFramingTests.hello(handshakeBytes: NameSourceLimits.tlsRecordFragmentBytes)
        let two = TLSClientHelloFramingTests.hello(handshakeBytes: NameSourceLimits.tlsRecordFragmentBytes - 5)
        let tiny = TLSClientHelloFramingTests.hello(handshakeBytes: 2731)
        return [
            HelloInRecords("one full record", full),
            HelloInRecords("a full record less five bytes, in two records", two, fragments: [16378]),
            HelloInRecords("2,731 one-byte records", tiny, fragments: [Int](repeating: 1, count: 2731)),
        ]
    }()

    /// The input a review measured: a hello of 16,050 bytes in records of one byte each.
    static let reviewersHello = HelloInRecords(
        "16,050 bytes in one-byte records",
        TLSClientHelloFramingTests.hello(handshakeBytes: 2675),
        fragments: [Int](repeating: 1, count: 2675)
    )

    /// The most a count can take the input past `NameSourceLimits.tlsBytesExamined`: before the handshake length
    /// has arrived, three one-byte records (18 bytes) can come before a record of the largest size, which the count
    /// takes to carry the whole message.
    static let countPastLimit = 18

    /// Valid hellos split into records of random sizes, as the seeded random tests split them.
    static let randomSplits: [(name: String, bytes: [UInt8])] = {
        var random = FuzzRandom(state: 20_261_210)
        return (0 ..< 60).map { index in
            let handshake = TLSFuzzInput.handshakes[random.below(TLSFuzzInput.handshakes.count)]
            return ("split at random \(index)", TLSFuzzInput.fragment(handshake.bytes, using: &random))
        }
    }()

    @Test func `the layouts write the same bytes as the builder`() {
        for (name, hello) in NameSourceCorpus.hellos + [("shortest", Self.shortest)] {
            for fragments in [[]] + Self.splits {
                let layout = HelloInRecords(name, hello, fragments: fragments)
                #expect(layout.bytes == hello.records(fragments: fragments).bytes, "\(layout.name)")
                #expect(readHello(layout.bytes).summary != nil, "\(layout.name)")
            }
        }
        for layout in Self.largest + [Self.reviewersHello] {
            #expect(readHello(layout.bytes).summary != nil, "\(layout.name)")
        }
        #expect(Self.largest.map(\.bytes.count) == [16389, 16389, 16386])
        #expect(Self.reviewersHello.bytes.count == 16050)
        for (name, bytes) in Self.randomSplits {
            #expect(readHello(bytes).summary != nil, "\(name)")
        }
        for total in [45, 46, 47, 300, 16384] {
            let message = HelloInRecords.shortestMessage(total)
            #expect(message.count == total)
            #expect(readHello(HelloInRecords.records(message, sizes: [total])).summary != nil, "\(total)")
        }
    }

    @Test func `before the first record's header has arrived, the count is the shortest hello's 50 bytes less those`() {
        #expect(readHello([]) == .needMoreBytes(atLeast: 50))
        #expect(readHello([22]) == .needMoreBytes(atLeast: 49))
        #expect(readHello([22, 3]) == .needMoreBytes(atLeast: 48))
        #expect(readHello([22, 3, 1]) == .needMoreBytes(atLeast: 47))
        #expect(readHello([22, 3, 1, 0]) == .needMoreBytes(atLeast: 46))
        // The first byte of a length counts for nothing until the second has arrived.
        #expect(readHello([22, 3, 1, 0x40]) == .needMoreBytes(atLeast: 46))
        let shortest = HelloInRecords.records(HelloInRecords.shortestMessage(45), sizes: [45])
        #expect(shortest.count == 50)
        #expect(readHello(shortest).summary != nil)
    }

    @Test func `in a hello in one record, the count is exactly the bytes still missing once its header has arrived`() {
        for layout in Self.layouts.filter({ $0.sizes.count == 1 }) + [Self.largest[0]] {
            let bytes = layout.bytes
            for cut in Self.cuts(bytes.count) {
                let expected = cut < 5 ? 50 - cut : bytes.count - cut
                #expect(readHello(bytes, prefix: cut) == .needMoreBytes(atLeast: expected), "\(layout.name) \(cut)")
            }
        }
    }

    @Test func `in a split hello, the count is the message bytes missing, and a header if this record cannot end it`() {
        var checked = 0
        for layout in Self.layouts.filter({ $0.sizes.count > 1 }) + Self.largest.dropFirst() {
            let bytes = layout.bytes
            for cut in Self.cuts(bytes.count) {
                let expected = layout.expectedCount(after: cut)
                #expect(readHello(bytes, prefix: cut).moreBytesNeeded == expected, "\(layout.name) \(cut)")
                checked += 1
            }
        }
        #expect(checked > 10000)
    }

    @Test func `a hello the count more bytes long is built after every prefix where no length has partly arrived`() {
        var built = 0
        var partly = 0
        for layout in Self.layouts + Self.largest {
            let bytes = layout.bytes
            // The same input is built for every cut in one record, so it is built and read only when that changes.
            var lastKey: [Int] = []
            var last: (bytes: [UInt8], isHello: Bool) = ([], false)
            for cut in Self.cuts(bytes.count) {
                let count = readHello(bytes, prefix: cut).moreBytesNeeded
                guard let place = layout.place(after: cut) else {
                    Issue.record("\(layout.name) \(cut): the hello is whole")
                    continue
                }
                let key = [place.record, place.headerWhole ? 1 : 0, place.received >= 4 ? 1 : 0]
                if key != lastKey {
                    let whole = layout.shortestWhole(at: place)
                    lastKey = key
                    last = (whole, readHello(whole).summary != nil)
                }
                guard last.bytes.prefix(cut) == bytes.prefix(cut) else {
                    // A length partly arrived can rule out the shortest hello, so the fewest may be more than the
                    // count.
                    #expect(place.lengthPartlyArrived, "\(layout.name) \(cut): none built")
                    partly += 1
                    continue
                }
                #expect(last.bytes.count - cut == count, "\(layout.name) \(cut): \(last.bytes.count - cut) built")
                #expect(last.isHello, "\(layout.name) \(cut): what was built is not a hello")
                built += 1
            }
        }
        #expect(built > 20000)
        #expect(partly < built / 20)
    }

    /// Every hello built, in one record and split, and every broken one: each length field set to 0, 1, its largest
    /// value and one past what is left, and a byte changed every seventh byte. Every prefix is read up to 3,000
    /// bytes, and a sample of longer inputs (`cuts`).
    @Test func `with fewer bytes than the count, no hello and no fault in its body come, in a built or broken hello`() {
        var inputs = (Self.layouts + Self.largest).map { ($0.name, $0.bytes) }
        let valid = inputs.count
        for (name, writer) in NameSourceCorpus.tls {
            let bytes = writer.bytes
            for field in writer.lengthFields {
                let left = bytes.count - field.offset - field.width
                for value in Set([0, 1, field.maximum, min(field.maximum, left + 1)]) {
                    let changed = bytes.setting(value, at: field.offset, width: field.width)
                    inputs.append(("\(name), \(field) = \(value)", changed))
                }
            }
            for index in stride(from: 0, to: bytes.count, by: 7) {
                var changed = bytes
                changed[index] ^= 0x41
                inputs.append(("\(name) byte \(index) changed", changed))
            }
        }
        var checked = 0
        var fromWholeMessages = 0
        for (index, (name, bytes)) in inputs.enumerated() {
            checked += Self.expectSoundCounts(bytes, name, isValid: index < valid, cuts: Self.cuts(bytes.count))
            fromWholeMessages += readHello(bytes).comesFromWholeMessage ? 1 : 0
        }
        #expect(checked > 200_000)
        #expect(fromWholeMessages > inputs.count / 2)
    }

    /// Valid hellos split at random: every prefix near the start of a record, where the count changes most, and
    /// every 17th byte between. The parser copies each whole record at each reading, so reading every prefix of
    /// these takes too long in a debug build.
    @Test func `with fewer bytes than the count, no hello comes, in hellos split at random`() {
        var checked = 0
        for (name, bytes) in Self.randomSplits {
            var starts: [Int] = []
            var position = 0
            while position + 5 <= bytes.count {
                starts.append(position)
                position += 5 + (Int(bytes[position + 3]) << 8 | Int(bytes[position + 4]))
            }
            let near = starts.flatMap { max(0, $0 - 2) ... $0 + 10 }
            let cuts = Set(near + Array(stride(from: 0, to: bytes.count, by: 17))).filter { $0 < bytes.count }
            checked += Self.expectSoundCounts(bytes, name, isValid: true, cuts: cuts.sorted())
        }
        #expect(checked > 3000)
    }

    @Test func `a refusal can come before the count`() {
        // 45 more asked for once the header has arrived; the next byte is not a client hello.
        #expect(readHello([22, 3, 1, 0, 45]) == .needMoreBytes(atLeast: 45))
        #expect(readHello([22, 3, 1, 0, 45, 2]) == .notTLS)
        // A later record of another type, before the hello is whole.
        let split = HelloInRecords("split", ClientHelloBuilder(), fragments: [50]).bytes
        #expect(readHello(split, prefix: 55).moreBytesNeeded ?? 0 > 1)
        #expect(readHello(Array(split.prefix(55)) + [23]) == .malformed(.recordNotHandshake))
    }

    /// The count leaves the limit out. In a hello split over several records it can take the input past
    /// `tlsBytesExamined`; no hello can then be read, and the parser says so before the count is reached.
    @Test func `a count past the limit comes only for a hello that cannot fit, refused before the count is reached`() {
        let full = TLSClientHelloFramingTests.hello(handshakeBytes: NameSourceLimits.tlsRecordFragmentBytes)
        let longer = TLSClientHelloFramingTests.hello(handshakeBytes: NameSourceLimits.tlsRecordFragmentBytes + 3)
        let inputs = [
            // The length is known; the next record's header would pass the limit.
            HelloInRecords("16,384 bytes in two records", full, fragments: [16000]),
            // The length is not known yet; three one-byte records come before one of the largest size.
            HelloInRecords("one-byte records, then a long one", longer, fragments: [1, 1, 1]),
        ]
        let limit = NameSourceLimits.tlsBytesExamined
        for layout in inputs {
            let bytes = layout.bytes
            #expect(readHello(bytes) == .tooLarge, "\(layout.name)")
            guard let refused = firstDefinitePrefix(bytes) else { continue }
            var most = 0
            for cut in Self.cuts(refused) {
                guard let count = readHello(bytes, prefix: cut).moreBytesNeeded else { continue }
                most = max(most, cut + count)
                if cut + count > limit {
                    #expect(refused < cut + count, "\(layout.name) \(cut): no answer before \(cut + count) bytes")
                }
            }
            #expect(most > limit, "\(layout.name): no count passed the limit")
            #expect(most <= limit + Self.countPastLimit, "\(layout.name)")
        }
        #expect(inputs[1].bytes.count - NameSourceLimits.tlsBytesExamined == Self.countPastLimit)
    }

    @Test func `a caller that waits for the count each time reads the reviewer's hello again at most 60 times`() {
        let bytes = Self.reviewersHello.bytes
        let caller = followCounts(bytes)
        #expect(caller.reading == readHello(bytes))
        #expect(caller.reading.summary != nil)
        #expect(caller.endedAt == bytes.count)
        #expect(caller.readings <= 60, "\(caller.readings) readings")
        // After 50 bytes: eight one-byte records and two bytes of the ninth's header. The 2,667 message bytes still
        // missing, and the 3 that header lacks.
        #expect(readHello(bytes, prefix: 50) == .needMoreBytes(atLeast: 2670))
        #expect(Self.shortest.handshake().count == 45)
    }

    @Test func `a caller that waits for the count each time reads every built hello again at most 60 times`() {
        let inputs = (Self.layouts + Self.largest).map { ($0.name, $0.bytes) } + Self.randomSplits
        for (name, bytes) in inputs {
            for first in [0, 1, 6] {
                let caller = followCounts(bytes, from: first)
                #expect(caller.reading == readHello(bytes), "\(name) from \(first)")
                #expect(caller.endedAt == bytes.count, "\(name) from \(first)")
                #expect(caller.readings <= 60, "\(name) from \(first): \(caller.readings) readings")
            }
        }
    }

    @Test func `a reading that needs more bytes encodes its count, and the form without one does not decode`() throws {
        let reading = TLSClientHelloReading.needMoreBytes(atLeast: 46)
        let data = try JSONEncoder().encode(reading)
        #expect(String(bytes: data, encoding: .utf8) == #"{"needMoreBytes":{"atLeast":46}}"#)
        #expect(try JSONDecoder().decode(TLSClientHelloReading.self, from: data) == reading)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(TLSClientHelloReading.self, from: Data(#"{"needMoreBytes":{}}"#.utf8))
        }
        #expect(!reading.isDefinite)
    }
}

extension TLSClientHelloCountTests {
    /// The prefixes to read of an input of `count` bytes: all of them up to 3,000; beyond, the first and last
    /// hundred and every 97th between.
    static func cuts(_ count: Int) -> [Int] {
        guard count > 3000 else { return Array(0 ..< count) }
        let sampled = Array(0 ..< 100) + Array(stride(from: 0, to: count, by: 97)) + Array(count - 100 ..< count)
        return Array(Set(sampled)).sorted()
    }

    /// Checks the counts at the prefixes of `bytes` in `cuts`, and returns how many asked for more.
    ///
    /// Readings are definite from the shortest prefix that gives one on (the boundary tests check this). Before it,
    /// each prefix asks for at least one more byte. When the answer was read from a whole handshake message, as a
    /// hello or a fault in its body, the count reaches no further than that shortest prefix, so no shorter extension
    /// can hold a whole message. For a valid hello, extending a prefix by exactly the count of the hello's own bytes
    /// is also read: it gives another answer that needs more, or the hello.
    static func expectSoundCounts(_ bytes: [UInt8], _ name: String, isValid: Bool, cuts: [Int]) -> Int {
        let whole = readHello(bytes)
        let end = firstDefinitePrefix(bytes) ?? bytes.count + 1
        if end <= bytes.count, readHello(bytes, prefix: end) != whole {
            Issue.record("\(name): \(readHello(bytes, prefix: end)) at \(end), \(whole) at \(bytes.count)")
        }
        var checked = 0
        for cut in cuts where cut < end {
            guard let count = readHello(bytes, prefix: cut).moreBytesNeeded else {
                Issue.record("\(name) \(cut): definite before \(end)")
                return checked
            }
            checked += 1
            guard count >= 1 else {
                Issue.record("\(name) \(cut): asks for \(count) more")
                return checked
            }
            guard whole.comesFromWholeMessage else { continue }
            guard cut + count <= end else {
                Issue.record("\(name) \(cut): asks for \(count) more, past \(end) where \(whole) comes")
                return checked
            }
            // At `end` the answer is `whole`, checked once above; short of it, the answer must still need more.
            if isValid, cut + count < end, case let extended = readHello(bytes, prefix: cut + count),
               extended.isDefinite
            {
                Issue.record("\(name) \(cut): \(extended) after \(count) more")
                return checked
            }
        }
        return checked
    }
}
