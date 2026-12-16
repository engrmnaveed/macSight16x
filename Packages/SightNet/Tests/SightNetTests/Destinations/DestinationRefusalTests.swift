// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightNet
import Testing

/// Every refusal of the knowledge base's reader, each with a file that has one thing wrong (destinations.md §6.2).
@Suite("Knowledge base files that are refused")
struct DestinationRefusalTests {
    @Test(arguments: DestinationRefusalCases.all)
    func `a file with one thing wrong is refused with that rule`(_ fault: RefusalCase) {
        #expect(KnowledgeFile.refusal(fault.file) == fault.refusal, "\(fault.name)")
    }

    static let sources: [(String, Bool)] = [
        ("https://code.example", true),
        ("https://code.example/docs/network#hosts", true),
        ("https://code.example:8443/a?b=c", true),
        ("https://c", true),
        ("https://code.example/" + String(repeating: "a", count: 235), true),
        ("https://code.example/" + String(repeating: "a", count: 236), false),
        ("https://", false),
        ("https:///docs", false),
        ("https://?q", false),
        ("https://#f", false),
        ("http://code.example", false),
        ("ftp://code.example", false),
        ("//code.example", false),
        ("https:/code.example", false),
        (" https://code.example", false),
        ("https://code.example/a b", false),
        ("https://code.example/\u{7F}", false),
        ("https://code.example/\u{9}", false),
        ("https://code.example/caf\u{E9}", false),
    ]

    @Test(arguments: sources)
    func `a source is an https address of printable ASCII with a host, at most 256 bytes`(
        _ text: String,
        allowed: Bool
    ) {
        #expect(DestinationFileReader.isSource(text) == allowed, "\(text.utf8.count) bytes")
    }

    @Test func `the file each case changes is read as it stands`() throws {
        let knowledge = try KnowledgeFile.read(KnowledgeFile.file())

        #expect(knowledge.services.count == 1)
        #expect(knowledge.sequence == 1)
        #expect(knowledge.suffixCheck == .checked)
    }

    @Test func `every refusal of the reader is reached by a case of its own`() {
        // The strict reader's refusals and the two counts of the whole file are reached in `DestinationLimitTests`;
        // its cost to the table's pool, in `DestinationTablePoolTests`.
        let reached = Set(DestinationRefusalCases.all.map(\.refusal))
            .union(DataFileRefusal.allCases.map(DestinationRefusal.init))
            .union([.tooManyServices, .tooManyDomains, .tooCostlyForTable])

        #expect(reached == Set(DestinationRefusal.allCases))
    }

    @Test(arguments: DataFileRefusal.allCases)
    func `each refusal of the strict reader is the knowledge base's refusal of the same name`(
        _ structural: DataFileRefusal
    ) {
        let refusal = DestinationRefusal(structural)

        #expect("\(refusal)" == "\(structural)")
        #expect(refusal.kind == (structural == .tooLarge ? .tooLarge : .malformed))
    }

    @Test(arguments: DataFileFieldRefusal.allCases)
    func `each refusal of the fields is the knowledge base's refusal of the same name`(_ field: DataFileFieldRefusal) {
        #expect("\(DestinationRefusal(field))" == "\(field)")
    }

    @Test func `no two shared refusals become one refusal of the knowledge base`() {
        let structural = Set(DataFileRefusal.allCases.map(DestinationRefusal.init))
        let fields = Set(DataFileFieldRefusal.allCases.map(DestinationRefusal.init))

        #expect(structural.count == DataFileRefusal.allCases.count)
        #expect(fields.count == DataFileFieldRefusal.allCases.count)
        #expect(structural.isDisjoint(with: fields))
    }

    @Test func `a person is told one of three things: too large, needs a newer Sight, or could not be checked`() {
        for refusal in DestinationRefusal.allCases {
            switch refusal {
            case .tooLarge: #expect(refusal.kind == .tooLarge)
            case .newerSchema: #expect(refusal.kind == .newerSchema)
            default: #expect(refusal.kind == .malformed, "\(refusal)")
            }
        }
    }

    @Test func `a file of the agent registry is refused as another kind of data file`() {
        // The agent registry's schema 1 shape (actors-and-agents §3), with made-up values.
        let agents: FixtureJSON = [
            "schema": 1, "kind": "agents", "sequence": 2, "updated": "2026-12-10",
            "agents": [[
                "key": "example-agent", "name": "Example Agent", "vendor": "Example Vendor", "kind": "agent",
                "surface": "cli", "sessionRoot": true,
                "match": [["kind": "codeSignature", "teamId": "EXAMPLETM1", "signingId": "com.example.agent"]],
                "modelHosts": ["api.agent.example"], "defaultScope": "coding-agent",
            ]],
        ]

        #expect(KnowledgeFile.refusal(agents) == .wrongFileKind)
    }
}
