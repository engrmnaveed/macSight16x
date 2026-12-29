// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightSampling
import Testing

/// What a comparison keeps, fact by fact: a process read in part is never kept, and a change of owner is a change.
extension ProcessCompareTests {
    /// A fact of the tool's that a read cannot get, and the script that makes it so.
    struct PartRead: Sendable, CustomTestStringConvertible {
        let fact: String
        let edit: @Sendable (inout ScriptedProcessCalls.Script) -> Void

        var testDescription: String {
            fact
        }
    }

    static let partReads = [
        PartRead(fact: "working folder") { $0.folders[40] = .failure(.notSupported) },
        PartRead(fact: "short name") { script in
            // Bytes that are not UTF-8.
            script.records[40] = [.success(KernelProcessRecord(
                key: tool,
                parentPID: 30,
                ownerUserID: Fixture.person,
                name: [0xFF, 0xFE, 0x41],
                hasExited: false
            ))]
        },
        PartRead(fact: "parent") { script in
            // The parent's pid holds no process whose record can be read.
            script.records[40] = [Kernel.record(tool, parent: 77)]
        },
        PartRead(fact: "path") { $0.paths[40] = .failure(.notSupported) },
        PartRead(fact: "program's identifier") { $0.identifiers[40] = .failure(.notSupported) },
    ]

    @Test(arguments: partReads)
    func `a process a whole scan read in part is not kept, and the next comparison reads it whole`(
        row: PartRead
    ) throws {
        var script = Self.script()
        row.edit(&script)
        let calls = ScriptedProcessCalls(script)
        let read = ProcessRead(calls: calls, personUserID: Fixture.person)
        let first = try read.scan(comparedWith: nil).get()
        #expect(first.baseline.entries[40] == nil)
        #expect(first.baseline.count == 3)
        let next = try read.scan(comparedWith: first.baseline).get()
        #expect(next.readWhole >= 1)
        #expect(next.unchanged == 3)
    }

    @Test(arguments: partReads)
    func `a process a comparison read whole in part is not kept either`(row: PartRead) throws {
        let calls = ScriptedProcessCalls(Self.script())
        let read = ProcessRead(calls: calls, personUserID: Fixture.person)
        let first = try read.scan(comparedWith: nil).get()
        #expect(first.baseline.count == 4)
        // The tool runs another program, so the comparison reads it whole, and that read misses one fact.
        calls.change { script in
            script.records[40] = [Kernel.record(Self.tool, parent: 30, name: "example-other")]
            row.edit(&script)
        }
        let changed = try read.scan(comparedWith: first.baseline).get()
        #expect(changed.readWhole == 1)
        #expect(changed.baseline.entries[40] == nil)
        let next = try read.scan(comparedWith: changed.baseline).get()
        #expect(next.readWhole >= 1)
    }

    @Test func `a change of owner alone is a change, for the person's processes and another account's`() throws {
        let calls = ScriptedProcessCalls(Self.script())
        let read = ProcessRead(calls: calls, personUserID: Fixture.person)
        let first = try read.scan(comparedWith: nil).get()
        calls.change { script in
            // The same start, parent and short name; another owner.
            script.records[30] = [Kernel.record(Self.shell, owner: Fixture.other)]
            script.records[50] = [Kernel.record(Self.daemon, owner: Fixture.person, name: "example-daemon")]
        }
        let compared = try read.scan(comparedWith: first.baseline).get()
        #expect(compared.readWhole == 2)
        #expect(compared.unchanged == 2)
        #expect((try? Self.facts(compared)[30]?.get())?.ownerUserID == .known(Fixture.other))
        #expect((try? Self.facts(compared)[50]?.get())?.ownerUserID == .known(Fixture.person))
    }
}
