// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import Testing

struct TypedIdentifierTests {
    private static let first = UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!
    private static let second = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!

    /// A record that holds two kinds of identifier, as a model type would.
    private struct Pair: Codable, Equatable {
        var actor: ActorID
        var session: SessionID
    }

    @Test func `encodes as its raw value alone`() throws {
        let data = try JSONEncoder().encode([ActorID(rawValue: Self.first)])
        let text = try #require(String(data: data, encoding: .utf8))
        #expect(text == #"["6F9619FF-8B86-D011-B42D-00C04FC964FF"]"#)
    }

    @Test func `round-trips through JSON inside a record`() throws {
        let pair = Pair(actor: ActorID(rawValue: Self.first), session: SessionID(rawValue: Self.second))
        let decoded = try JSONDecoder().decode(Pair.self, from: JSONEncoder().encode(pair))
        #expect(decoded == pair)
        #expect(decoded.actor.rawValue == Self.first)
        #expect(decoded.session.rawValue == Self.second)
    }

    @Test func `rejects a keyed container and a malformed value`() {
        let keyed = Data(#"[{"rawValue":"6F9619FF-8B86-D011-B42D-00C04FC964FF"}]"#.utf8)
        let malformed = Data(#"["not an identifier"]"#.utf8)
        let number = Data("[42]".utf8)
        for data in [keyed, malformed, number] {
            #expect(throws: DecodingError.self) {
                try JSONDecoder().decode([ActorID].self, from: data)
            }
        }
    }

    @Test func `a dictionary keyed by identifiers encodes as a JSON object`() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let counts = [RuleID(rawValue: Self.second): 2, RuleID(rawValue: Self.first): 1]
        let text = try #require(String(data: encoder.encode(counts), encoding: .utf8))
        #expect(text == #"{"00000000-0000-0000-0000-000000000002":2,"6F9619FF-8B86-D011-B42D-00C04FC964FF":1}"#)
        #expect(try JSONDecoder().decode([RuleID: Int].self, from: Data(text.utf8)) == counts)
    }

    @Test func `a key that is not an identifier is rejected`() {
        let data = Data(#"{"not an identifier":1}"#.utf8)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode([RuleID: Int].self, from: data)
        }
    }

    @Test func `the coding key is the raw value's text`() {
        let key = ActorID(rawValue: Self.first).codingKey
        #expect(key.stringValue == "6F9619FF-8B86-D011-B42D-00C04FC964FF")
        #expect(key.intValue == nil)
        #expect(ActorID(codingKey: key) == ActorID(rawValue: Self.first))
    }

    @Test func `equality and hashing follow the raw value`() {
        let one = ScopeID(rawValue: Self.first)
        let same = ScopeID(rawValue: Self.first)
        let other = ScopeID(rawValue: Self.second)
        #expect(one == same)
        #expect(one != other)
        #expect(Set([one, same, other]).count == 2)
    }

    @Test func `new identifiers are unique`() {
        let made = (0 ..< 1000).map { _ in EventID() }
        #expect(Set(made).count == made.count)
    }
}
