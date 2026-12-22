// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// The budget of the table's sections and of its 4 MiB (M3-22, policy-engine §8.5): what is set aside for the data
/// files is the most any file their readers accept can take, the shares fit together, and with every one of them full
/// every pause is in the table the filter reads.
@Suite("The table's budget: every section and the 4 MiB")
struct TableBudgetTests {
    /// A compiler with the data files that take the most of the table: the knowledge base of the most services and the
    /// largest registry.
    static let largestFiles = Result {
        try DestinationClassesPoolShareTests.compiler(
            registry: RegistryLimitFile.registry(RegistryLimitFile.most(on: .codingAgent)),
            knowledgeBase: KnowledgeBaseLimitFile(KnowledgeBaseLimitFile.mostServices).bytes
        )
    }

    /// The figures, exactly, so that a limit changed in another package or a share changed here is looked at. From the
    /// first release the policy's and the pauses' may be raised and never lowered.
    @Test func `the shares of every section, written out`() {
        struct Row {
            let section: TableSection
            let knowledgeBase: Int
            let registry: Int
            let policy: Int
            let pauses: Int
            let left: Int
        }
        func row(_ section: TableSection, _ files: (Int, Int), _ person: (Int, Int), _ left: Int) -> Row {
            Row(
                section: section,
                knowledgeBase: files.0,
                registry: files.1,
                policy: person.0,
                pauses: person.1,
                left: left
            )
        }
        let rows = [
            row(.strings, (491_520, 32817), (425_984, 32768), 65487),
            row(.actors, (0, 256), (384, 320), 64),
            row(.services, (2048, 0), (0, 0), 0),
            row(.classes, (16384, 0), (0, 0), 49152),
            row(.scopes, (0, 256), (3840, 0), 0),
            row(.nameEntries, (0, 4096), (126_976, 0), 0),
            row(.addressEntries, (0, 1024), (130_048, 0), 0),
            row(.groupEntries, (0, 768), (130_304, 0), 0),
            row(.rules, (0, 0), (4096, 0), 0),
            row(.grants, (0, 0), (4096, 0), 0),
            row(.sessions, (0, 0), (0, 0), 1024),
            row(.knownNames, (0, 0), (0, 0), 65536),
            row(.knownAddresses, (0, 0), (0, 0), 65536),
            row(.usualUpload, (0, 0), (0, 0), 1024),
            row(.paused, (0, 0), (0, 320), 704),
        ]
        #expect(rows.map(\.section) == TableSection.allCases)
        for row in rows {
            #expect(TableBudget.mostInKnowledgeBase(row.section) == row.knowledgeBase, "\(row.section)")
            #expect(TableBudget.mostInRegistry(row.section) == row.registry, "\(row.section)")
            #expect(TableBudget.mostInPolicy(row.section) == row.policy, "\(row.section)")
            #expect(TableBudget.mostInPauses(row.section) == row.pauses, "\(row.section)")
            #expect(TableBudget.shares(row.section) + row.left == row.section.maximumCount, "\(row.section)")
        }
    }

    @Test func `the shares of the 4 MiB, written out, leave 122,571 bytes for sessions and history`() {
        #expect(TableBudget.bytes(TableBudget.mostInKnowledgeBase) == 1_007_616)
        #expect(TableBudget.bytes(TableBudget.mostInRegistry) == 142_385)
        #expect(TableBudget.bytes(TableBudget.mostInPauses) == 37888)
        #expect(TableBudget.policyBytes == 2_883_584)
        #expect(TableBudget.policyBytes == 2816 * 1024)
        #expect(TableBudget.leftForObservedBytes == 122_571)
    }

    /// The pauses hold every agent and bot a registry can list and 64 more actors.
    @Test func `the pauses' share of the actors is the registry's and 64`() {
        #expect(TableBudget.pausedActors == RegistryLimits.entries + 64)
        #expect(TableBudget.mostInPauses(.paused) == TableBudget.pausedActors)
    }

    @Test func `the largest knowledge base takes exactly what is set aside for one`() throws {
        let file = KnowledgeBaseLimitFile(KnowledgeBaseLimitFile.mostServices)
        let compiler = try DestinationClassesPoolShareTests.compiler(
            registry: TableFixture.emptyRegistry,
            knowledgeBase: file.bytes
        )
        let table = try compiler.compile(CompileCase.policy())
        for section in TableSection.allCases {
            #expect(table.count(section) == TableBudget.mostInKnowledgeBase(section), "\(section)")
        }
        #expect(table.encodedByteCount - TableLimits.firstSectionOffset
            == TableBudget.bytes(TableBudget.mostInKnowledgeBase))
    }

    @Test func `the largest registry takes what is set aside for one, on the preset that takes the most`() throws {
        for preset in RegistryEntry.ScopePreset.allCases {
            let entries = RegistryLimitFile.most(on: preset)
            let registry = try RegistryLimitFile.registry(entries)
            #expect(registry.tablePoolBytes == RegistryLimits.tablePoolBytes, "\(preset)")
            let table = try DestinationClassesPoolShareTests.compiler(registry: registry, knowledgeBase: nil)
                .compile(CompileCase.policy())
            for section in TableSection.allCases {
                let aside = TableBudget.mostInRegistry(section)
                #expect(table.count(section) <= aside, "\(preset), \(section)")
                #expect(preset != .codingAgent || table.count(section) == aside, "\(preset), \(section)")
            }
        }
    }

    /// Every share full at once, with the policy's entries of each kind in turn. The pool alone is 49 bytes short: the
    /// presets' three categories are the knowledge base's too, and the pool holds a string once.
    @Test(arguments: PolicyCap.allCases)
    func `with every share full at once every pause is in the table the filter reads`(_ cap: PolicyCap) throws {
        let compiler = try Self.largestFiles.get()
        let paused = PolicyLimit.pauses(costing: TablePoolBudget.pausesBytes, most: true)
        #expect(paused.count == TableBudget.pausedActors)
        let policy = cap.policy(paused: paused)
        let admitted = try AdmittedPolicy(policy)
        let wanted = Set(paused.map(ActorName.init))

        // Before a larger registry and knowledge base arrive, and with them: the same policy, every pause in both.
        let before = try TableFixture.compiler.compile(admitted, generation: 1)
        #expect(PolicyLimit.paused(before) == wanted)
        let table = try compiler.compile(admitted, generation: 2)
        #expect(PolicyLimit.paused(table) == wanted)
        #expect(table.encodedByteCount == TableLimits.totalBytes - TableBudget.leftForObservedBytes - 49)
        for section in [TableSection.actors, .scopes, .rules, .grants, .paused, .services, .classes] {
            #expect(table.count(section) == TableBudget.shares(section), "\(section)")
        }
        #expect(table.count(.strings) == TableBudget.shares(.strings) - 49)
        #expect(cap != .names || table.count(.nameEntries) == TableBudget.shares(.nameEntries))
        #expect(cap != .groups || table.count(.groupEntries) == TableBudget.shares(.groupEntries))

        // With more sessions and history than there is room for, those are left out, and no pause is.
        let observed = TableCostTests.Large()
        let full = try compiler.compile(
            admitted,
            generation: 3,
            sessions: observed.sessions,
            history: observed.history
        )
        #expect(full.header.knownShed)
        let read = try TableDecoder.decode(TableEncoder.encode(full))
        #expect(read == full)
        #expect(PolicyLimit.paused(read) == wanted)
        for section in [TableSection.scopes, .rules, .grants, .nameEntries, .addressEntries, .groupEntries] {
            #expect(read.count(section) == table.count(section), "\(section)")
        }
        print(
            "M3-22 every section at its share, entries of \(cap): table \(table.encodedByteCount) bytes;",
            "with sessions and history \(full.encodedByteCount), \(full.sessions.count) of",
            "\(observed.sessions.count) sessions kept"
        )

        // Pausing every agent at once is never refused, whatever is full.
        var all = policy
        all.paused.allAgents = true
        #expect(try compiler.compile(AdmittedPolicy(all), generation: 4).header.allAgentsPaused)
    }

    /// A name that history keeps as the exact host costs the pool all its bytes, and no two such names share a record.
    /// Admission counts none of it: such names take what the shares leave, like the rest of history, and no more.
    @Test func `history of the longest exact hosts takes what the shares leave, and never a pause`() throws {
        let compiler = try Self.largestFiles.get()
        let paused = PolicyLimit.pauses(costing: TablePoolBudget.pausesBytes, most: true)
        let policy = PolicyCap.groups.policy(paused: paused)
        let admitted = try AdmittedPolicy(policy)
        // `amazonaws.com` has a public suffix beneath it, so each host under it is kept whole: 253 bytes each.
        let filling = [63, 63, 47].map { String(repeating: "x", count: $0) }.joined(separator: ".")
        let hosts = Set((0 ..< 2000).map { place in
            let own = "h\(place)-".padding(toLength: 63, withPad: "x", startingAt: 0)
            return KnownDestination.name(TableFixture.observed("\(own).\(filling).amazonaws.com"))
        })
        let table = try compiler.compile(admitted, generation: 2, history: DestinationHistory(
            byActor: [policy.scopes[0].owner: hosts],
            onThisMac: hosts,
            usualUpload: [:]
        ))
        #expect(PolicyLimit.paused(table) == Set(paused.map(ActorName.init)))
        #expect(table.header.knownShed && table.knownNames.allSatisfy { $0.kind == .host })
        // As many as fit: one more, of 255 bytes with its kind and length, would not.
        let left = TableSection.strings.maximumCount - (TableBudget.shares(.strings) - 49)
        #expect(table.knownNames.count == left / 255)
        #expect(try TableDecoder.decode(TableEncoder.encode(table)) == table)
    }
}
