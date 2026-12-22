// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import Testing

/// The other half of "Copy as filter": the copied text, parsed and put to a record, matches the name it was copied
/// from and no name that differs from it.
extension FilterCopyTests {
    /// A record of which only the name a copied key reads is known.
    static func record(_ key: FilterCopyKey, _ name: ObservedString) -> FilterConnection {
        var record = SampleConnection.unknown
        switch key {
        case .actor: record.actor = .known(FilterActorNames(shown: name, identifier: nil))
        case .process: record.processName = .known(name)
        case .session: record.session = .known(name)
        case .rule: record.rule = .known(name)
        case .host: record.hostName = .known(name)
        }
        return record
    }

    /// Names one step from `name`: a scalar more, a scalar less, a scalar changed, an ASCII letter in its other case.
    static func neighbors(of name: [Unicode.Scalar], using random: inout SeededGenerator) -> [[Unicode.Scalar]] {
        let position = random.below(name.count)
        let added = random.pick(HostileText.pieces).unicodeScalars.first!
        var changed = name
        changed[position] = name[position] == "x" ? "y" : "x"
        var shorter = name
        shorter.remove(at: position)
        var longer = name
        longer.insert(added, at: position)
        var neighbors = [changed, shorter, longer, name + [added], [added] + name]
        if let letter = name.firstIndex(where: FilterScalars.isASCIILetter) {
            var recased = name
            recased[letter] = Unicode.Scalar(UInt8(name[letter].value) ^ 0x20)
            neighbors.append(recased)
        }
        return neighbors
    }

    @Test func `a copied name matches that name and none near it`() throws {
        var checked = 0
        for seed in Self.seeds {
            var random = SeededGenerator(state: seed)
            let name = HostileText.name(using: &random)
            let near = Self.neighbors(of: scalars(name), using: &random)
            for key in FilterCopyKey.allCases {
                let copied = try Filter(parsing: Filter.copiedText(key, ObservedString(name)), for: .connections)
                let evaluator = FilterEvaluator(copied)
                #expect(evaluator.answer(for: Self.record(key, ObservedString(name))) == .yes, "seed \(seed) \(key)")
                for other in near {
                    let observed = ObservedString(text(other))
                    // Two host names are one when the host rule reads them as one.
                    let host = key == .host ? HostName(observed) : nil
                    let same = host != nil && host == HostName(ObservedString(name))
                    let found = evaluator.answer(for: Self.record(key, observed))
                    #expect(found == (same ? .yes : .no), "seed \(seed) \(key)")
                    checked += 1
                }
            }
        }
        #expect(checked > 100_000)
    }

    /// The longest names there are, and one that was cut to the same text.
    @Test(arguments: FilterCopyKey.allCases)
    func `a copied name says nothing of a longer name that was cut to it`(key: FilterCopyKey) throws {
        let longest = String(repeating: "a", count: 4096)
        let evaluator = try FilterEvaluator(parsed(Filter.copiedText(key, ObservedString(longest))))
        #expect(evaluator.answer(for: Self.record(key, ObservedString(longest))) == .yes)
        #expect(evaluator.answer(for: Self.record(key, ObservedString(longest + "b"))) == .notKnown)
        #expect(evaluator.answer(for: Self.record(key, ObservedString(String(longest.dropLast())))) == .no)
    }
}
