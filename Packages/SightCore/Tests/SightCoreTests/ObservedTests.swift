// SPDX-License-Identifier: Apache-2.0

import SightCore
import Testing

struct ObservedTests {
    /// A stand-in for a fact with numbers in it, where a zero would be easy to mistake for "unknown".
    struct Counts: Codable, Hashable {
        var sent: UInt64
        var received: UInt64
    }

    let known = Observed.known(Counts(sent: 10, received: 20))
    let notCovered = Observed<Counts>.unknown(.notCovered)
    let notReported = Observed<Counts>.unknown(.notReported)

    @Test func `a known fact and an unknown one are never equal`() {
        #expect(known != notCovered)
        #expect(notCovered != notReported)
        #expect(Observed.known(Counts(sent: 0, received: 0)) != notCovered)
    }

    @Test func `an unknown fact says why and holds no value`() {
        #expect(known.isKnown)
        #expect(known.unknownReason == nil)
        #expect(!notCovered.isKnown)
        #expect(notCovered.unknownReason == .notCovered)
        #expect(notReported.unknownReason == .notReported)
        if case .known = notCovered {
            Issue.record("an unknown fact matched as a value")
        }
    }

    @Test func `mapping keeps unknown unknown, with its reason`() {
        #expect(known.map(\.sent) == .known(10))
        #expect(notCovered.map(\.sent) == .unknown(.notCovered))
        #expect(notReported.map(\.sent) == .unknown(.notReported))
    }

    @Test func `a fact survives coding unchanged, known or not`() throws {
        for fact in [known, notCovered, notReported] {
            #expect(try Coding.throughJSON(fact) == fact)
            #expect(try Coding.throughPropertyList(fact) == fact)
        }
    }

    @Test func `a known fact is coded under one key and an unknown one under another`() throws {
        let knownObject = try Coding.object(known)
        #expect(Set(knownObject.keys) == ["known"])
        let unknownObject = try Coding.object(notCovered)
        #expect(Set(unknownObject.keys) == ["unknown"])
        #expect(unknownObject["unknown"] as? String == "notCovered")
    }

    @Test(arguments: [
        "0",
        "\"\"",
        "null",
        "{}",
        "{\"known\":null}",
        "{\"known\":0}",
        "{\"unknown\":null}",
        "{\"unknown\":\"somethingElse\"}",
        "{\"known\":{\"sent\":1,\"received\":2},\"unknown\":\"notCovered\"}",
    ])
    func `nothing but a value or a reason decodes as a fact`(json: String) {
        #expect(throws: DecodingError.self) {
            try Coding.decode(Observed<Counts>.self, fromJSON: json)
        }
    }

    @Test func `a zero is a value, and only when the provider says so`() throws {
        let zero = try Coding.decode(Observed<Counts>.self, fromJSON: "{\"known\":{\"sent\":0,\"received\":0}}")
        #expect(zero == .known(Counts(sent: 0, received: 0)))
        #expect(zero != notCovered)
    }
}
