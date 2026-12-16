// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightNet
import Testing

/// Seeded mutations of the bundled list: cut, changed, huge, deep, with a byte order mark, a carriage return or a
/// NUL. The reader never traps or hangs; it reads the file or refuses it, and the slowest read is printed.
@Suite("Public suffix list against hostile input")
struct SuffixHostileInputTests {
    enum Mutation: CaseIterable {
        case cut
        case changeBytes
        case insertBOM
        case insertZeroWidthNoBreakSpace
        case insertCarriageReturn
        case insertNUL
        case insertHighByte
        case longLine
        case repeatRule
        case dropMarker
        case manyDots
    }

    static func mutate(_ bytes: [UInt8], _ mutation: Mutation, using random: inout SuffixRandom) -> [UInt8] {
        var bytes = bytes
        let place = random.below(bytes.count)
        if let inserted = insertion(for: mutation, using: &random) {
            // A byte order mark counts only at the start. The same bytes past it are U+FEFF, a character: in a
            // comment it is read, and in a rule it is encoded like any other. The test on the bundled file's Unicode
            // labels is what keeps it out of rules.
            bytes.insert(contentsOf: inserted, at: mutation == .insertBOM ? 0 : place)
            return bytes
        }
        switch mutation {
        case .cut:
            bytes.removeSubrange(place...)
        case .changeBytes:
            for _ in 0 ..< 1 + random.below(8) {
                bytes[random.below(bytes.count)] = UInt8(truncatingIfNeeded: random.next())
            }
        case .repeatRule:
            if let range = bytes.firstRange(of: Array((SuffixFixture.beginICANN + "\n").utf8)) {
                bytes.insert(contentsOf: Array("com\n".utf8), at: range.upperBound)
            }
        case .dropMarker:
            if let range = bytes.firstRange(of: Array(SuffixFixture.beginPrivate.utf8)) {
                bytes.removeSubrange(range)
            }
        default:
            break
        }
        return bytes
    }

    /// The bytes a mutation inserts, or `nil` if it inserts none.
    static func insertion(for mutation: Mutation, using random: inout SuffixRandom) -> [UInt8]? {
        switch mutation {
        case .insertBOM, .insertZeroWidthNoBreakSpace: [0xEF, 0xBB, 0xBF]
        case .insertCarriageReturn: [0x0D]
        case .insertNUL: [0x00]
        case .insertHighByte: [UInt8(0x80 + random.below(0x80))]
        case .longLine: [UInt8](repeating: UInt8(ascii: "a"), count: 900 + random.below(400))
        case .manyDots: [UInt8](repeating: NameBytes.dot, count: 1 + random.below(300))
        default: nil
        }
    }

    @Test func `seeded mutations of the bundled list are read or refused, never trapped`() throws {
        try #require(!BundledList.bytes.isEmpty)
        var slowest: Duration = .zero
        var refused = 0
        var read = 0
        let clock = ContinuousClock()
        for seed in UInt64(0) ..< 60 {
            var random = SuffixRandom(state: seed)
            let mutation = Mutation.allCases[Int(seed) % Mutation.allCases.count]
            let bytes = Self.mutate(BundledList.bytes, mutation, using: &random)
            var list = PublicSuffixList.notRead
            let took = clock.measure {
                list = PublicSuffixList(checkedBytes: bytes)
            }
            slowest = max(slowest, took)
            if list.refusal == nil {
                read += 1
                // A list that is read still answers every lookup.
                _ = try list.registrableDomain(of: host("www.example.co.uk"), in: .icannAndPrivate)
            } else {
                refused += 1
            }
            if [.insertBOM, .insertCarriageReturn, .insertNUL, .repeatRule, .dropMarker].contains(mutation) {
                #expect(list.refusal != nil, "seed \(seed): \(mutation) was read")
            }
        }
        print("Hostile lists: \(read) read, \(refused) refused, slowest \(slowest)")
        #expect(refused > 0)
    }

    /// The bound is on processor time, not the wall clock: a busy machine makes a read wait, and waiting is not the
    /// reader's cost (M0-23).
    @Test func `files built to be costly are refused quickly`() {
        let files: [DomainCase<[UInt8], PublicSuffixRefusal>] = [
            DomainCase("huge", [UInt8](repeating: UInt8(ascii: "a"), count: 64 * 1_048_576), .tooLarge),
            DomainCase("one line of 1 MiB", [UInt8](repeating: UInt8(ascii: "a"), count: 1_048_576), .lineTooLong),
            DomainCase("a million line feeds", [UInt8](repeating: 0x0A, count: 1_000_000), .tooManyLines),
            DomainCase(
                "one rule of many empty labels",
                SuffixFixture.bytes(icann: [String(repeating: ".", count: 1000)]),
                .emptyLabel
            ),
            DomainCase(
                "one rule of 500 labels",
                SuffixFixture.bytes(icann: [[String](repeating: "a", count: 500).joined(separator: ".")]),
                .ruleTooLong
            ),
            DomainCase(
                "a Unicode label of 1,000 bytes",
                SuffixFixture.bytes(icann: [String(repeating: "\u{10FFFF}", count: 250)]),
                .labelTooLong
            ),
        ]
        for file in files {
            var refusal: PublicSuffixRefusal?
            let took = processorTime {
                refusal = SuffixFixture.refusal(file.input)
            }
            print("\(file.name): \(String(describing: refusal)), \(took)")
            #expect(refusal == file.expected, "\(file.name)")
            #expect(took < .seconds(2), "\(file.name)")
        }
    }
}
