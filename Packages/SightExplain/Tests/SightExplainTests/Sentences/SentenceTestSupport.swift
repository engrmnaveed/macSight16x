// SPDX-License-Identifier: Apache-2.0

import CryptoKit
import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
import SightNet
import Testing

// Names for the sentence tests. "Claude Code", "Anthropic" and "acme-api" are the copy guide's sample names (§8),
// for checking words only. The agent and the service are made as names a data file validated, so no registry key,
// team, signing identifier or path is stated for them (hard rule 8). The registry fixture below is made up in the
// way SightActors' own fixtures are: team EXAMPLETM1 and EXAMPLETM2, identifiers com.example.*, hosts under .example.

/// The root of this checkout.
enum Repository {
    static let root = URL(filePath: #filePath)
        .deletingLastPathComponent() // Sentences
        .deletingLastPathComponent() // SightExplainTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // SightExplain
        .deletingLastPathComponent() // Packages
        .deletingLastPathComponent()

    /// A file's bytes. One that is not there fails the test that asks for it.
    static func bytes(_ path: String) -> [UInt8] {
        do {
            return try [UInt8](Data(contentsOf: root.appending(path: path)))
        } catch {
            Issue.record(error, "\(path) could not be read")
            return []
        }
    }
}

/// Names as the tests make them.
enum Names {
    /// A name a data file validated, as the knowledge base's reader will give one (M2-09).
    static func validated(_ text: String) -> SentenceName {
        SentenceName(validated: ObservedString(text))
    }

    static let claudeCode = validated("Claude Code")
    static let anthropic = validated("Anthropic")

    /// An observed process, app or project name, checked against the fixture registry's names.
    static func observed(_ text: String, reserved: ReservedNames = Registry.reserved) -> SentenceName {
        SentenceName(observed: ObservedString(text), reserved: reserved)
    }

    /// A host name read by the observed rule, cut against the bundled public suffix list.
    static func host(_ text: String, suffixes: PublicSuffixList = Suffixes.bundled) throws -> SentenceName {
        let host = try #require(HostName(ObservedString(text)), "not a host name")
        return SentenceName(host: host, suffixes: suffixes)
    }
}

/// A registry file with two made-up entries, read through every rule.
enum Registry {
    static let json = """
    {"schema":1,"kind":"agents","sequence":1,"updated":"2026-12-10","agents":[\
    {"key":"example-agent","name":"Example Agent","vendor":"Example Vendor","kind":"agent","surface":"cli",\
    "sessionRoot":true,"match":[{"kind":"codeSignature","teamId":"EXAMPLETM1","signingId":"com.example.agent"}],\
    "modelHosts":["api.agent.example"],"defaultScope":"coding-agent"},\
    {"key":"example-bot","name":"Exämple Bøt","vendor":"Example Vendor","kind":"bot","surface":"service",\
    "sessionRoot":false,"match":[{"kind":"codeSignature","teamId":"EXAMPLETM2","signingId":"com.example.bot"}],\
    "modelHosts":["api.bot.example"],"defaultScope":"assistant-bot"}]}
    """

    static let registry: AgentRegistry? = try? AgentRegistry(decoding: Array(json.utf8))

    static var reserved: ReservedNames {
        registry.map(ReservedNames.init(registry:)) ?? .withoutRegistry
    }

    static func entry(_ key: String) throws -> RegistryEntry {
        let registry = try #require(registry, "the fixture registry was refused")
        return try #require(registry.entries.first { $0.key.rawValue == key }, "no entry \(key)")
    }
}

/// The fixed names and the copy guide's sample agents (§8) with a vendor each where a test needs one, made without a
/// registry file, so that no made-up identifier stands beside a real product's name.
enum Samples {
    static let reserved = ReservedNames(names: ReservedNames.fixed + [
        ReservedNames.Name("Claude Code", vendor: "Anthropic"),
        ReservedNames.Name("Codex", vendor: "OpenAI"),
        ReservedNames.Name("Cursor", vendor: nil),
    ])

    static func observed(_ text: String) -> SentenceName {
        Names.observed(text, reserved: reserved)
    }
}

/// The bundled public suffix list, read from this checkout with its digest.
enum Suffixes {
    static let bundled: PublicSuffixList = {
        let bytes = Repository.bytes("Resources/Registry/public_suffix_list.dat")
        return PublicSuffixList(bundled: bytes, sha256: Array(SHA256.hash(data: bytes)))
    }()
}

/// Numbers as the copy guide writes them, in US English.
enum Formats {
    static let formatter = SightFormatter(
        locale: Locale(identifier: "en_US"),
        calendar: Calendar(identifier: .gregorian),
        timeZone: .gmt
    )
}

/// The copy guide's tables, read from the guide itself so the expected words cannot drift from it unnoticed.
enum CopyGuide {
    static let path = "docs/design/copy-guide.md"

    /// The cells of the row whose first cell is `first`, in the first table after the line that starts with
    /// `heading`, without backticks.
    static func row(_ first: String, after heading: String) throws -> [String] {
        let rows = try table(after: heading)
        return try #require(rows.first { $0.first == first }, "no row \(first) after \(heading)")
    }

    /// The cells of every row of the first table after the line that starts with `heading`, without backticks, in the
    /// order of the guide.
    static func table(after heading: String) throws -> [[String]] {
        let lines = try lines()
        let start = try #require(lines.firstIndex { $0.hasPrefix(heading) }, "no line starting with \(heading)")
        return lines[(start + 1)...]
            .drop { !$0.hasPrefix("|") }
            .prefix { $0.hasPrefix("|") }
            .dropFirst(2)
            .map { line in
                line.split(separator: "|", omittingEmptySubsequences: false)
                    .dropFirst()
                    .dropLast()
                    .map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "`", with: "") }
            }
    }

    /// The line of the guide that starts with `prefix`.
    static func line(startingWith prefix: String) throws -> String {
        try #require(lines().first { $0.hasPrefix(prefix) }, "no line starting with \(prefix)")
    }

    static func lines() throws -> [String] {
        let text = try #require(String(validating: Repository.bytes(path), as: UTF8.self), "no copy guide")
        return text.components(separatedBy: "\n")
    }

    /// The example of a §3 sentence pattern.
    static func pattern(_ event: String) throws -> String {
        let cells = try row(event, after: "## 3. Sentence patterns")
        return try #require(cells.last)
    }

    /// The sentence of a §4 status.
    static func status(_ state: String) throws -> String {
        let cells = try row(state, after: "## 4. Status sentences")
        return try #require(cells.last)
    }
}

/// What a sentence may hold of direction, line and control characters.
enum Scalars {
    static let firstStrongIsolate: Unicode.Scalar = "\u{2068}"
    static let popDirectionalIsolate: Unicode.Scalar = "\u{2069}"

    /// Every character that sets or overrides the direction of text: marks, embeddings, overrides, isolates.
    static let direction: Set<UInt32> = [
        0x061C, 0x200E, 0x200F, 0x202A, 0x202B, 0x202C, 0x202D, 0x202E, 0x2066, 0x2067, 0x2068, 0x2069,
    ]

    /// Whether every direction character in the text is an isolate pair the sentence opened and closed: first-strong
    /// isolates and pops only, never a pop before its isolate, none left open.
    static func directionIsPaired(_ text: String) -> Bool {
        var open = 0
        for scalar in text.unicodeScalars where direction.contains(scalar.value) {
            switch scalar {
            case firstStrongIsolate: open += 1
            case popDirectionalIsolate:
                guard open > 0 else { return false }
                open -= 1
            default: return false
            }
        }
        return open == 0
    }

    /// Whether the text holds a control character, a line or paragraph separator, or a line break of any kind.
    static func hasControlOrBreak(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            switch scalar.properties.generalCategory {
            case .control, .lineSeparator, .paragraphSeparator: true
            default: false
            }
        }
    }

    /// The text with a wrapping isolate pair taken off, if it has one.
    static func unwrapped(_ text: String) -> String {
        var scalars = Array(text.unicodeScalars)
        guard scalars.first == firstStrongIsolate, scalars.last == popDirectionalIsolate else { return text }
        scalars.removeFirst()
        scalars.removeLast()
        return String(String.UnicodeScalarView(scalars))
    }
}
