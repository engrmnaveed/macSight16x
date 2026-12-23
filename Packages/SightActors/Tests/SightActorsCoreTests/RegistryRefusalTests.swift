// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import Testing

/// A file with one thing wrong, and the refusal it must get.
struct FaultCase: Sendable, CustomTestStringConvertible {
    var name: String
    var file: JSONValue
    var refusal: RegistryRefusal

    init(_ name: String, _ file: JSONValue, _ refusal: RegistryRefusal) {
        self.name = name
        self.file = file
        self.refusal = refusal
    }

    var testDescription: String {
        name
    }
}

/// A file whose one entry is this.
func withEntry(_ entry: JSONValue) -> JSONValue {
    File.file(agents: [entry])
}

/// A file whose one entry has this one rule.
func withRule(_ rule: JSONValue) -> JSONValue {
    File.file(agents: [File.entry(match: [rule])])
}

enum FaultCases {
    static let schema: [FaultCase] = [
        FaultCase("a newer schema", File.file(schema: 2), .newerSchema),
        FaultCase("a newer schema with unknown fields", File.file(schema: 2).with([("extra", 1)]), .newerSchema),
        FaultCase("a newer schema with a placeholder", File.file(schema: 2, kind: "VERIFY"), .newerSchema),
        FaultCase("schema 0", File.file(schema: 0), .unsupportedSchema),
        FaultCase("a negative schema", File.file(schema: .number("-1")), .unsupportedSchema),
        FaultCase("a schema with a fraction", File.file(schema: .number("1.0")), .unsupportedSchema),
        FaultCase("a schema with an exponent", File.file(schema: .number("1e0")), .unsupportedSchema),
        FaultCase("a schema as text", File.file(schema: "1"), .wrongType),
        FaultCase("no schema", File.file().with(without: ["schema"]), .missingField),
        FaultCase("a file of another kind", File.file(kind: "destinations"), .wrongFileKind),
        FaultCase("a kind in other letters", File.file(kind: "Agents"), .wrongFileKind),
        FaultCase("no kind", File.file().with(without: ["kind"]), .missingField),
        FaultCase("a field the schema does not define", File.file().with([("signature", "x")]), .unknownField),
        FaultCase("the top level as an array", [File.file()], .wrongType),
        FaultCase("the top level as text", "agents", .wrongType),
    ]

    static let file: [FaultCase] = [
        FaultCase("sequence 0", File.file(sequence: 0), .badSequence),
        FaultCase("a negative sequence", File.file(sequence: .number("-3")), .badSequence),
        FaultCase("a sequence with a fraction", File.file(sequence: .number("2.5")), .badSequence),
        FaultCase("a sequence with an exponent", File.file(sequence: .number("1e3")), .badSequence),
        FaultCase("a sequence of 19 digits", File.file(sequence: .number("1234567890123456789")), .badSequence),
        FaultCase("a sequence as text", File.file(sequence: "1"), .wrongType),
        FaultCase("a sequence of null", File.file(sequence: .null), .wrongType),
        FaultCase("no sequence", File.file().with(without: ["sequence"]), .missingField),
        FaultCase("a day that does not exist", File.file(updated: "2026-02-29"), .badDate),
        FaultCase("a month that does not exist", File.file(updated: "2026-13-01"), .badDate),
        FaultCase("day zero", File.file(updated: "2026-12-00"), .badDate),
        FaultCase("a two-digit year", File.file(updated: "26-12-10"), .badDate),
        FaultCase("slashes in a date", File.file(updated: "2026/12/10"), .badDate),
        FaultCase("a date with a time", File.file(updated: "2026-12-10T00:00:00Z"), .badDate),
        FaultCase("a year before 1970", File.file(updated: "1969-12-31"), .badDate),
        FaultCase("an empty date", File.file(updated: ""), .badDate),
        FaultCase("a date as a number", File.file(updated: 20_261_210), .wrongType),
        FaultCase("agents as an object", File.file(agents: ["example-agent": File.entry()]), .wrongType),
        FaultCase("an entry that is not an object", File.file(agents: ["example-agent"]), .wrongType),
        FaultCase("no agents", File.file().with(without: ["agents"]), .missingField),
    ]

    static let placeholder: [FaultCase] = [
        FaultCase("a team still to be read", withRule(File.signature(team: "VERIFY")), .placeholder),
        FaultCase("an identifier still to be read", withRule(File.signature(id: "VERIFY")), .placeholder),
        FaultCase("a path still to be read", withRule(File.path(directory: "/opt/VERIFY")), .placeholder),
        FaultCase("a placeholder inside a name", withEntry(File.entry(name: "Example VERIFY Agent")), .placeholder),
        FaultCase("a placeholder as a host", withEntry(File.entry(modelHosts: ["VERIFY"])), .placeholder),
        FaultCase("a placeholder in a key of the file", File.file().with([("VERIFY", 1)]), .placeholder),
        FaultCase(
            "a placeholder written with an escape",
            withEntry(File.entry(vendor: .raw("\"\\u0056ERIFY\""))),
            .placeholder
        ),
    ]

    /// One scalar as text. The compiler does not take every noncharacter in a literal.
    static func scalar(_ value: UInt32) -> String {
        String(Unicode.Scalar(value)!)
    }

    /// A name or vendor that may be drawn as nothing, or as something it is not, where a reviewer could miss it. The
    /// Hangul fillers, the variation selectors and the grapheme joiner are letters or marks that draw nothing: only
    /// the rule for default-ignorable code points refuses them. Noncharacters have an age (U+FFFF is from Unicode 1.1),
    /// so only the noncharacter rule refuses them.
    static let invisibleText: [FaultCase] = [
        ("a name of one Hangul filler", "\u{3164}"),
        ("a name of one Hangul choseong filler", "\u{115F}"),
        ("a name of one halfwidth Hangul filler", "\u{FFA0}"),
        ("a name of variation selectors", "\u{FE0F}\u{FE0F}"),
        ("a name of a variation selector and a space", "\u{FE0F} \u{FE0F}"),
        ("a combining grapheme joiner", "Exam\u{034F}ple"),
        ("a variation selector after a letter", "Example\u{FE0E}"),
        ("a variation selector beyond the first plane", "Example\u{E0100}"),
        ("a Mongolian variation selector", "Example\u{180B}"),
        ("a language tag", "Example\u{E0001}"),
        ("an unassigned scalar", "Example\u{0378}"),
        ("an unassigned scalar beyond the first plane", "Example\u{2FFFD}"),
        ("a noncharacter at the end of the first plane", "Example\u{FFFF}"),
        ("a noncharacter among the Arabic forms", scalar(0xFDD0) + "Example"),
        ("a noncharacter beyond the first plane", "Example\u{1FFFE}"),
        ("a name starting with a combining accent", "\u{0301}Example"),
        ("a name starting with a spacing mark", "\u{0903}Example"),
        ("a name starting with an enclosing mark", "\u{20DD}Example"),
    ].flatMap { name, text in
        [
            FaultCase("\(name), in a name", withEntry(File.entry(name: .string(text))), .badDisplayText),
            FaultCase("\(name), in a vendor", withEntry(File.entry(vendor: .string(text))), .badDisplayText),
        ]
    }

    /// A name or vendor with a character newer than Unicode 15.0. A system whose tables are older than the character
    /// would call it unassigned and refuse the file, so every system refuses it, and a name means the same on each.
    /// The ages are Unicode's own (its `DerivedAge.txt`).
    static let newerThanUnicode15: [FaultCase] = [
        ("an ideographic description character from Unicode 15.1", "Example \u{2FFC}"),
        ("a CJK stroke from Unicode 15.1", "Example \u{31EF}"),
        ("a CJK ideograph from Unicode 15.1", "Example \u{2EBF0}"),
        ("a legacy computing symbol from Unicode 16.0", "Example \u{1CC00}"),
        ("an emoji from Unicode 16.0", "Example \u{1FAE9}"),
        ("an Arabic letter from Unicode 17.0", "Example \u{088F}"),
    ].flatMap { name, text in
        [
            FaultCase("\(name), in a name", withEntry(File.entry(name: .string(text))), .badDisplayText),
            FaultCase("\(name), in a vendor", withEntry(File.entry(vendor: .string(text))), .badDisplayText),
        ]
    }

    static let entry: [FaultCase] = [
        FaultCase("an empty key", withEntry(File.entry(key: "")), .badKey),
        FaultCase("a key with capitals", withEntry(File.entry(key: "Example-Agent")), .badKey),
        FaultCase("a key with an underscore", withEntry(File.entry(key: "example_agent")), .badKey),
        FaultCase("a key with a space", withEntry(File.entry(key: "example agent")), .badKey),
        FaultCase("a key with a Cyrillic letter", withEntry(File.entry(key: "ex\u{0430}mple")), .badKey),
        FaultCase("a key as a number", withEntry(File.entry(key: 7)), .wrongType),
        FaultCase("a key kept for programs the person named", withEntry(File.entry(key: "told-agent")), .reservedKey),
        FaultCase("the reserved start alone", withEntry(File.entry(key: "told-")), .reservedKey),
        FaultCase("a told app", withEntry(File.entry(key: "told-app", kind: "app", sessionRoot: false)), .reservedKey),
        FaultCase(
            "a repeated key",
            File.file(agents: [File.entry(), File.entry(match: [File.signature(id: "com.example.b")])]),
            .repeatedKey
        ),
        FaultCase("an empty name", withEntry(File.entry(name: "")), .badDisplayText),
        FaultCase("a right-to-left override", withEntry(File.entry(name: "Example \u{202E}tnegA")), .badDisplayText),
        FaultCase("a direction isolate", withEntry(File.entry(name: "Example \u{2067}Agent")), .badDisplayText),
        FaultCase("a zero-width space", withEntry(File.entry(name: "Example\u{200B}Agent")), .badDisplayText),
        FaultCase("a line feed", withEntry(File.entry(name: "Example\nAgent")), .badDisplayText),
        FaultCase("a NUL", withEntry(File.entry(name: "Example\u{0}")), .badDisplayText),
        FaultCase("a line separator", withEntry(File.entry(name: "Example\u{2028}Agent")), .badDisplayText),
        FaultCase("a private-use character", withEntry(File.entry(name: "\u{F8FF} Example")), .badDisplayText),
        FaultCase("a name starting with a space", withEntry(File.entry(name: " Example Agent")), .badDisplayText),
        FaultCase("a trailing no-break space", withEntry(File.entry(name: "Example Agent\u{A0}")), .badDisplayText),
        FaultCase("a byte order mark", withEntry(File.entry(vendor: "\u{FEFF}Example Vendor")), .badDisplayText),
    ] + invisibleText + newerThanUnicode15 + [
        FaultCase("kind system, which only the resolver decides", withEntry(File.entry(kind: "system")), .unknownValue),
        FaultCase("a kind in other letters", withEntry(File.entry(kind: "Agent")), .unknownValue),
        FaultCase("an unknown surface", withEntry(File.entry(surface: "terminal")), .unknownValue),
        FaultCase("sessionRoot as text", withEntry(File.entry(sessionRoot: "true")), .wrongType),
        FaultCase("an app that starts sessions", withEntry(File.entry(kind: "app")), .appStartsSessions),
        FaultCase("the scope that reaches everything", withEntry(File.entry(defaultScope: "trusted")), .unknownValue),
        FaultCase("the person's own scope", withEntry(File.entry(defaultScope: "custom")), .unknownValue),
        FaultCase("a scope by its shown name", withEntry(File.entry(defaultScope: "Coding agent")), .unknownValue),
        FaultCase("match as an object", withEntry(File.entry(match: File.signature())), .wrongType),
        FaultCase("a field the entry does not define", withEntry(File.entry().with([("config", [])])), .unknownField),
    ] + ["key", "name", "vendor", "kind", "surface", "sessionRoot", "match", "modelHosts", "defaultScope"].map {
        FaultCase("an entry with no \($0)", withEntry(File.entry().with(without: [$0])), .missingField)
    }

    static let rule: [FaultCase] = [
        FaultCase(
            "a bundle identifier rule",
            withRule(["kind": "bundleIdentifier", "bundleId": "com.example.agent"]),
            .unknownValue
        ),
        FaultCase("an argument rule", withRule(["kind": "argumentPattern", "pattern": "agent"]), .unknownValue),
        FaultCase("a rule with no kind", withRule(File.signature().with(without: ["kind"])), .missingField),
        FaultCase("a rule that is not an object", withRule("codeSignature"), .wrongType),
        FaultCase("a signature rule with no team", withRule(File.signature().with(without: ["teamId"])), .missingField),
        FaultCase(
            "a signature rule with no signing identifier",
            withRule(File.signature().with(without: ["signingId"])),
            .missingField
        ),
        FaultCase(
            "a signature rule with a folder",
            withRule(File.signature().with([("directory", "/opt/example/bin")])),
            .unknownField
        ),
        FaultCase("a team of nine characters", withRule(File.signature(team: "EXAMPLETM")), .badTeam),
        FaultCase("a team in lower case", withRule(File.signature(team: "exampletm1")), .badTeam),
        FaultCase("an empty team", withRule(File.signature(team: "")), .badTeam),
        FaultCase("a team with a Kelvin sign", withRule(File.signature(team: "EXAMPLET\u{212A}1")), .badTeam),
        FaultCase("a team of null", withRule(File.signature(team: .null)), .wrongType),
        FaultCase("an empty signing identifier", withRule(File.signature(id: "")), .badSigningIdentifier),
        FaultCase(
            "an identifier with a space",
            withRule(File.signature(id: "com.example agent")),
            .badSigningIdentifier
        ),
        FaultCase(
            "an identifier with an accent",
            withRule(File.signature(id: "com.example.agént")),
            .badSigningIdentifier
        ),
        FaultCase(
            "an identifier with a trailing NUL",
            withRule(File.signature(id: "com.example.agent\u{0}")),
            .badSigningIdentifier
        ),
        FaultCase("a path rule with a team", withRule(File.path().with([("teamId", "EXAMPLETM1")])), .unknownField),
        FaultCase("a path rule with no folder", withRule(File.path().with(without: ["directory"])), .missingField),
        FaultCase("a path rule with no name", withRule(File.path().with(without: ["name"])), .missingField),
    ]

    static let repeated: [FaultCase] = [
        FaultCase(
            "one signature in two entries",
            File.file(agents: [File.entry(), File.entry(key: "other-agent")]),
            .repeatedSignature
        ),
        FaultCase(
            "one signature twice in an entry",
            withEntry(File.entry(match: [File.signature(), File.signature()])),
            .repeatedSignature
        ),
        FaultCase(
            "one path in two entries",
            File.file(agents: [File.entry(match: [File.path()]), File.entry(key: "other-agent", match: [File.path()])]),
            .repeatedPath
        ),
        FaultCase(
            "one path twice in an entry",
            withEntry(File.entry(match: [File.path(), File.path()])),
            .repeatedPath
        ),
        FaultCase(
            "one path in other letters, the same file on the usual volume",
            File.file(agents: [
                File.entry(match: [File.path(directory: "/opt/example/bin")]),
                File.entry(key: "other-agent", match: [File.path(directory: "/opt/Example/bin")]),
            ]),
            .repeatedPath
        ),
        FaultCase(
            "one name in two entries",
            File.file(agents: [
                File.entry(),
                File.entry(key: "other-agent", name: "Example Agent", match: [File.signature(id: "com.example.other")]),
            ]),
            .repeatedName
        ),
        FaultCase(
            "one name in two entries of different vendors",
            File.file(agents: [
                File.entry(),
                File.entry(
                    key: "other-agent",
                    name: "Example Agent",
                    vendor: "Other Vendor",
                    match: [File.signature(id: "com.example.other")]
                ),
            ]),
            .repeatedName
        ),
        FaultCase(
            "one name with an accent written as one character and as a letter and a combining mark",
            File.file(agents: [
                File.entry(name: "Caf\u{E9} Agent"),
                File.entry(key: "other-agent", name: "Cafe\u{301} Agent", match: [File.signature(id: "com.example.b")]),
            ]),
            .repeatedName
        ),
        FaultCase(
            "one name with the letter K and with the Kelvin sign",
            File.file(agents: [
                File.entry(name: "Kit Agent"),
                File.entry(key: "other-agent", name: "\u{212A}it Agent", match: [File.signature(id: "com.example.b")]),
            ]),
            .repeatedName
        ),
        FaultCase(
            "one model host twice",
            withEntry(File.entry(modelHosts: ["api.agent.example", "api.agent.example"])),
            .repeatedHost
        ),
    ]
}

@Suite("Refusals of a registry file")
struct RegistryRefusalTests {
    @Test(arguments: FaultCases.schema + FaultCases.file + FaultCases.placeholder)
    func `each fault in a file is refused with its own reason`(_ fault: FaultCase) {
        #expect(File.refusal(fault.file) == fault.refusal, "\(fault.name)")
    }

    @Test(arguments: FaultCases.entry + FaultCases.rule + FaultCases.repeated)
    func `each fault in an entry is refused with its own reason`(_ fault: FaultCase) {
        #expect(File.refusal(fault.file) == fault.refusal, "\(fault.name)")
    }

    @Test func `the placeholder is the upper-case word only`() {
        #expect(File.refusal(withEntry(File.entry(name: "Example Verify Agent"))) == nil)
    }

    @Test(arguments: [
        "Example Agent", "Exa\u{0308}mple Agent", "Ex\u{E4}mple Agent \u{1F600}", "Example Agent 2",
        "\u{E9}xample", "\u{4E2D}\u{6587} Agent", "Example\u{0301} Agent",
    ])
    func `a name made of visible letters, marks after a letter and emoji reads`(_ name: String) {
        #expect(File.refusal(withEntry(File.entry(name: .string(name), vendor: .string(name)))) == nil)
    }

    /// Unicode 15.0 is the newest version a name's characters may come from, and its own characters read.
    @Test(arguments: [
        "Example \u{1FA75}", "Example \u{1F6DC}", "Example \u{11F04}",
        // Assigned characters that draw blank or as a box still read: a reviewer reads every name.
        "Example \u{2800}", "Example \u{FFFC}", "Example \u{FFFD}",
    ])
    func `a name with characters from Unicode 15.0 or before reads`(_ name: String) {
        #expect(File.refusal(withEntry(File.entry(name: .string(name), vendor: .string(name)))) == nil)
    }

    /// Names are compared under canonical equivalence only: a name in other letter case, with another space, or with
    /// a compatibility form such as the "fi" ligature is another name.
    @Test func `a name that differs in letter case, in a space or in a compatibility form is another name`() {
        let file = File.file(agents: [
            File.entry(name: "Example Agent"),
            File.entry(key: "second", name: "example agent", match: [File.signature(id: "com.example.second")]),
            File.entry(key: "third", name: "Example  Agent", match: [File.signature(id: "com.example.third")]),
            File.entry(key: "fourth", name: "file Agent", match: [File.signature(id: "com.example.fourth")]),
            File.entry(key: "fifth", name: "\u{FB01}le Agent", match: [File.signature(id: "com.example.fifth")]),
        ])

        #expect(File.refusal(file) == nil)
    }

    @Test func `one vendor for two entries with two names reads`() {
        let file = File.file(agents: [
            File.entry(),
            File.entry(key: "other-agent", name: "Other Agent", match: [File.signature(id: "com.example.other")]),
        ])

        #expect(File.refusal(file) == nil)
    }

    @Test(arguments: ["told", "toldagent", "my-told-agent", "tol-d"])
    func `a key that does not start as a reserved one does reads`(key: String) {
        #expect(File.refusal(File.file(agents: [File.entry(key: .string(key))])) == nil)
    }

    @Test func `one team with two signing identifiers reads`() {
        let file = File.file(agents: [
            File.entry(),
            File.entry(key: "other-agent", match: [File.signature(id: "com.example.other-agent")]),
        ])

        #expect(File.refusal(file) == nil)
    }

    @Test func `every refusal a file can get is reached by a case`() {
        let reached = Set((FaultCases.schema + FaultCases.file + FaultCases.placeholder + FaultCases.entry
                + FaultCases.rule + FaultCases.repeated).map(\.refusal))
        // The rest are reached in the structural pass's tests, the limits, the path and host rules, the cost to the
        // table's pool (`RegistryTablePoolTests`) and the entries that are browsers (`RegistryBrowserEntryTests`).
        let elsewhere: Set<RegistryRefusal> = [
            .tooLarge, .notUTF8, .notJSON, .nestedTooDeep, .duplicateKey, .tooManyMembers, .textTooLong,
            .tooManyEntries, .tooCostlyForTable, .badRuleCount, .badPath, .systemFolder, .sharedFolder, .interpreter,
            .badHost, .tooManyHosts, .browserStartsSessions,
        ]

        #expect(reached.union(elsewhere) == Set(RegistryRefusal.allCases))
    }
}
