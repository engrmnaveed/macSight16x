// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightNet
import Testing

// Fixtures for the knowledge base. Every service, owner, domain and source here is made up, under the names reserved
// for examples and tests (`example`, `test`); none is a real service (hard rule 8). The public suffix lists are made up
// too, except the bundled list where a test says it uses it.

/// A JSON value written by a test, member order and repeated keys included, so that a file can be made with exactly
/// one thing wrong.
enum FixtureJSON: Sendable, ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByBooleanLiteral,
    ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral
{
    case object([(String, FixtureJSON)])
    case array([FixtureJSON])
    case string(String)
    case number(String)
    case bool(Bool)
    case null
    /// Text written exactly as given.
    case raw(String)

    init(stringLiteral value: String) {
        self = .string(value)
    }

    init(integerLiteral value: Int) {
        self = .number(String(value))
    }

    init(booleanLiteral value: Bool) {
        self = .bool(value)
    }

    init(arrayLiteral elements: FixtureJSON...) {
        self = .array(elements)
    }

    init(dictionaryLiteral elements: (String, FixtureJSON)...) {
        self = .object(elements)
    }

    /// The value as JSON text.
    var text: String {
        switch self {
        case let .object(members):
            "{" + members.map { Self.quoted($0.0) + ":" + $0.1.text }.joined(separator: ",") + "}"
        case let .array(elements):
            "[" + elements.map(\.text).joined(separator: ",") + "]"
        case let .string(value):
            Self.quoted(value)
        case let .number(value), let .raw(value):
            value
        case let .bool(value):
            value ? "true" : "false"
        case .null:
            "null"
        }
    }

    /// The value as the bytes of a file.
    var bytes: [UInt8] {
        Array(text.utf8)
    }

    /// How deep objects and arrays nest in the value, as the strict reader counts it: an object or an array is one
    /// deeper than the deepest value in it, and anything else is 0. Text written as it is counts 0.
    var depth: Int {
        switch self {
        case let .object(members): 1 + (members.map(\.1.depth).max() ?? 0)
        case let .array(elements): 1 + (elements.map(\.depth).max() ?? 0)
        case .string, .number, .bool, .null, .raw: 0
        }
    }

    /// `count` arrays, each inside the one before, the innermost empty: `count` deep.
    static func arrays(_ count: Int) -> FixtureJSON {
        var value: FixtureJSON = []
        for _ in 1 ..< max(1, count) {
            value = [value]
        }
        return value
    }

    /// The same object with members added at the end and others taken out.
    func with(_ extra: [(String, FixtureJSON)] = [], without omitted: Set<String> = []) -> FixtureJSON {
        guard case let .object(members) = self else { return self }
        return .object(members.filter { !omitted.contains($0.0) } + extra)
    }

    /// JSON text for a string: quotes, backslashes and control characters escaped, everything else as it is.
    static func quoted(_ value: String) -> String {
        var result = "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\"": result += "\\\""
            case "\\": result += "\\\\"
            case "\u{00}" ..< "\u{20}": result += String(format: "\\u%04X", scalar.value)
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result + "\""
    }
}

/// Schema 1 knowledge base files and their parts, each valid unless a test changes one thing.
enum KnowledgeFile {
    static func file(
        schema: FixtureJSON = 1,
        kind: FixtureJSON = "destinations",
        sequence: FixtureJSON = 1,
        updated: FixtureJSON = "2026-12-11",
        services: FixtureJSON = [service()]
    ) -> FixtureJSON {
        ["schema": schema, "kind": kind, "sequence": sequence, "updated": updated, "services": services]
    }

    /// A service. Unless a test names it, its name follows its key, so that two services in one file have two names.
    static func service(
        key: FixtureJSON = "example-code-host",
        name: FixtureJSON? = nil,
        owner: FixtureJSON = "Example Owner",
        category: FixtureJSON = "code-hosting",
        description: FixtureJSON = "Hosts source code for the examples.",
        domains: FixtureJSON = ["code.example"],
        sharedDomains: FixtureJSON = [],
        sources: FixtureJSON = ["https://code.example/docs/network"]
    ) -> FixtureJSON {
        var shown: FixtureJSON = "Example Code Host"
        if let name {
            shown = name
        } else if case let .string(text) = key, text != "example-code-host" {
            shown = .string("Example " + text)
        }
        return [
            "key": key, "name": shown, "owner": owner, "category": category, "description": description,
            "domains": domains, "sharedDomains": sharedDomains, "sources": sources,
        ]
    }

    /// A file with one service, this one.
    static func with(_ service: FixtureJSON) -> FixtureJSON {
        file(services: [service])
    }

    /// Services whose keys are `service-0`, `service-1` and so on, each with the domain `s<n>.code.example`.
    static func numbered(_ count: Int, from first: Int = 0) -> [FixtureJSON] {
        (first ..< first + count)
            .map { service(key: .string("service-\($0)"), domains: [.string("s\($0).code.example")]) }
    }

    /// Reads a file's bytes against a suffix list: the fixture list unless a test names another.
    static func read(_ value: FixtureJSON, suffixes: PublicSuffixList = FixtureSuffixes.list) throws(DestinationRefusal)
        -> DestinationKnowledgeBase
    {
        try DestinationKnowledgeBase(decoding: value.bytes, suffixes: suffixes)
    }

    /// The refusal for a file, or `nil` if it is read.
    static func refusal(
        _ value: FixtureJSON,
        suffixes: PublicSuffixList = FixtureSuffixes.list
    ) -> DestinationRefusal? {
        refusal(value.bytes, suffixes: suffixes)
    }

    static func refusal(_ bytes: [UInt8], suffixes: PublicSuffixList = FixtureSuffixes.list) -> DestinationRefusal? {
        do {
            _ = try DestinationKnowledgeBase(decoding: bytes, suffixes: suffixes)
            return nil
        } catch {
            return error
        }
    }
}

/// A made-up public suffix list for the knowledge base's tests, with a rule of each kind in each section.
enum FixtureSuffixes {
    /// ICANN: the endings `example` and `test`, `co.example` under the first, a wildcard over `wild.example` and an
    /// exception to it. Private: `pages.example` and `cdn.test`, under which customers get names.
    static let icann = ["example", "test", "co.example", "*.wild.example", "!www.wild.example"]
    static let privateRules = ["pages.example", "cdn.test"]

    static let list = SuffixFixture.list(icann: icann, private: privateRules)

    /// A list that was refused for its digest.
    static let refused = PublicSuffixList(
        bundled: SuffixFixture.bytes(icann: icann),
        sha256: [UInt8](repeating: 0, count: 32)
    )
}

/// One case of a table test of refusals: a file with one thing wrong and the refusal it must give.
struct RefusalCase: Sendable, CustomTestStringConvertible {
    let name: String
    let file: FixtureJSON
    let refusal: DestinationRefusal

    init(_ name: String, _ file: FixtureJSON, _ refusal: DestinationRefusal) {
        self.name = name
        self.file = file
        self.refusal = refusal
    }

    var testDescription: String {
        name
    }
}

/// A seeded random number generator for the knowledge base's tests: the suffix tests' own (SplitMix64).
typealias KnowledgeRandom = SuffixRandom

/// The seed and count of one seeded run, from `SIGHT_FUZZ_SEED` and `SIGHT_FUZZ_COUNT` or the defaults.
struct KnowledgeFuzzRun {
    let firstSeed: UInt64
    let count: Int

    init(defaultCount: Int) {
        let environment = ProcessInfo.processInfo.environment
        firstSeed = environment["SIGHT_FUZZ_SEED"].flatMap { UInt64($0) } ?? 0
        count = environment["SIGHT_FUZZ_COUNT"].flatMap { Int($0) } ?? defaultCount
    }

    /// Whether the run is at least as long as the default, so that the share of each outcome can be held to a floor.
    func isFull(defaultCount: Int) -> Bool {
        count >= defaultCount
    }
}
