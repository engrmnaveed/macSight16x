// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import Testing

/// What a process table keeps of the programs a process ran before the one its record gives
/// (docs/engineering/actors-and-agents.md §2, "An answer of no session has a rule of its own").
@Suite("What a process left")
struct ProcessPastTests {
    typealias Table = ProcessTableStateTests

    static let key = Table.key(200)

    /// The record of the process at a moment, running this program.
    static func record(_ program: Program, parent: ProcessKey? = Table.root, at time: TimeInterval) -> ObservedProcess {
        var process = Table.running(key, parent: parent, last: time)
        process.executablePath = program.path
        process.signing = program.signing
        return process
    }

    /// A table that was given these programs of one process, one after the other.
    static func table(_ programs: [Program]) -> ProcessTableState {
        var table = ProcessTableState()
        for (index, program) in programs.enumerated() {
            let process = record(program, at: TimeInterval(index))
            table.apply(index == 0 ? .appeared(process) : .changed(process))
        }
        return table
    }

    static func says(_ past: ProcessPast, _ programs: [Program]) -> Bool {
        past.programs.count == programs.count && zip(past.programs, programs).allSatisfy { kept, program in
            kept.executablePath == program.path && kept.signing == program.signing
        }
    }

    /// The program before its signature is read.
    static func unread(_ program: Program) -> Program {
        Program(path: program.path, signing: .unknown(.notReported))
    }

    /// The program with the same path, identifier and team, and another state of its signature.
    static func signed(_ program: Program, isAdHoc: Bool = false, _ validity: SignatureValidity) -> Program {
        guard case var .known(signing) = program.signing else { return program }
        signing.isAdHoc = isAdHoc
        signing.validity = validity
        return Program(path: program.path, signing: .known(signing))
    }

    static func tool(_ number: Int) -> Program {
        .team("/opt/example/bin/tool-\(number)", id: "com.example.tool-\(number)")
    }

    struct Row: CustomTestStringConvertible {
        var name: String
        var ran: [Program]
        var left: [Program]
        var isWhole = true

        var testDescription: String {
            name
        }
    }

    static let rows = [
        Row(name: "one program", ran: [.zsh], left: []),
        Row(name: "the same one again", ran: [.zsh, .zsh, .zsh], left: []),
        Row(name: "another in its place", ran: [.zsh, .curl], left: [.zsh]),
        Row(name: "and back", ran: [.zsh, .curl, .zsh], left: [.zsh, .curl]),
        Row(name: "and back again", ran: [.zsh, .curl, .zsh, .curl, .zsh], left: [.zsh, .curl]),
        Row(name: "its signature read late", ran: [unread(.agent), .agent], left: []),
        Row(name: "replaced once its signature was read", ran: [unread(.agent), .agent, .zsh], left: [.agent]),
        Row(name: "replaced before that", ran: [unread(.agent), .zsh], left: [unread(.agent)]),
        Row(name: "nothing of it read at first", ran: [.unreadable, .zsh], left: []),
        Row(name: "another that cannot be read", ran: [.zsh, .unreadable], left: [.zsh]),
        Row(name: "its signature read no more", ran: [.agent, unread(.agent)], left: [.agent]),
        Row(name: "the same path, signed by another", ran: [.agent, .agentLookAlike], left: [.agent]),
        // Whoever signs a file writes its identifier and team, so only the rest says whether they are true.
        Row(
            name: "the same identifier and team, ad hoc",
            ran: [.agent, signed(.agent, isAdHoc: true, .validWithoutAppleAnchor), .zsh],
            left: [.agent, signed(.agent, isAdHoc: true, .validWithoutAppleAnchor)]
        ),
        Row(
            name: "the same identifier and team, on a signature that is not valid",
            ran: [signed(.agent, .invalid), .agent, .zsh], left: [signed(.agent, .invalid), .agent]
        ),
        Row(name: "four others", ran: (0 ... 4).map(tool), left: (0 ... 3).map(tool)),
        Row(name: "five others", ran: (0 ... 5).map(tool), left: (0 ... 3).map(tool), isWhole: false),
        Row(
            name: "four others, each twice",
            ran: (0 ... 3).map(tool) + (0 ... 3).map(tool) + [.zsh], left: (0 ... 3).map(tool)
        ),
        Row(
            // Two ways to write one letter, which Swift takes for the same text. They could be two files.
            name: "a path that reads the same and is not the same bytes",
            ran: [.team("/opt/example/caf\u{E9}", id: "com.example.a"), .team(
                "/opt/example/cafe\u{301}",
                id: "com.example.a"
            )],
            left: [.team("/opt/example/caf\u{E9}", id: "com.example.a")]
        ),
        Row(
            name: "an identifier that reads the same and is not the same bytes",
            ran: [.team("/opt/example/a", id: "caf\u{E9}"), .team("/opt/example/a", id: "cafe\u{301}"), .zsh],
            left: [.team("/opt/example/a", id: "caf\u{E9}"), .team("/opt/example/a", id: "cafe\u{301}")]
        ),
        Row(
            name: "a team that reads the same and is not the same bytes",
            ran: [.team("/opt/example/a", id: "a", team: "caf\u{E9}"), .team(
                "/opt/example/a", id: "a", team: "cafe\u{301}"
            )],
            left: [.team("/opt/example/a", id: "a", team: "caf\u{E9}")]
        ),
    ]

    @Test(arguments: rows)
    func `the table keeps each different program a process left`(row: Row) {
        let past = Self.table(row.ran).past(of: Self.key)
        #expect(Self.says(past, row.left))
        #expect(past.isWhole == row.isWhole)
        #expect((past == .nothingLeft) == row.left.isEmpty)
    }

    @Test func `of a process the table does not hold it says that nothing is kept`() {
        let table = Self.table([.zsh, .curl])
        #expect(table.past(of: Table.key(201)) == .notKept)
        #expect(!ProcessPast.notKept.isWhole)
        // So does a table that keeps no programs, of any process.
        let snapshot = ProcessSnapshot(table.processes)
        #expect(snapshot.past(of: Self.key) == .notKept)
    }

    @Test func `what a process left is let go with its record, and not brought back with its key`() {
        var table = Self.table([.zsh, .curl])
        table.apply(.exited(Table.gone(Self.record(.curl, at: 1), at: 2)))
        #expect(Self.says(table.past(of: Self.key), [.zsh]))
        let released = table.apply(Table.gap(2, 200))
        #expect(released == [Self.key])
        #expect(table.past(of: Self.key) == .notKept)
        table.apply(.appeared(Self.record(.curl, at: 201)))
        #expect(table.past(of: Self.key) == .nothingLeft)
    }

    @Test func `a final record that gives another program than the last one seen counts`() {
        var table = Self.table([.zsh])
        table.apply(.exited(Table.gone(Self.record(.curl, at: 1), at: 2)))
        #expect(Self.says(table.past(of: Self.key), [.zsh]))
        // Nothing reported after the exit does.
        table.apply(.changed(Self.record(.git, at: 3)))
        #expect(Self.says(table.past(of: Self.key), [.zsh]))
    }

    @Test func `a resync counts once it is whole, what a voided one said never does`() {
        var table = Self.table([.zsh])
        table.apply(Table.gap(0, 5, .subscriberFellBehind))
        table.apply(.appeared(Self.record(.git, at: 5)))
        table.apply(Table.gap(5, 9, .subscriberFellBehind))
        table.apply(.appeared(Self.record(.curl, at: 9)))
        #expect(table.past(of: Self.key) == .nothingLeft)
        table.apply(.resynchronized)
        #expect(Self.says(table.past(of: Self.key), [.zsh]))
    }

    @Test func `a process whose known parent gave way to another has a past that is not whole`() {
        // The stream contract has a process keep the parent it was first reported with. If a provider breaks it, what
        // lay above the process before is not what a walk finds, and the table says so.
        for (first, second, isWhole) in [
            (Table.root, Table.shell, false), (Table.root, nil, false), (nil, Table.root, true),
            (Table.root, Table.root, true),
        ] {
            var table = ProcessTableState()
            table.apply(.appeared(Self.record(.zsh, parent: first, at: 0)))
            table.apply(.changed(Self.record(.zsh, parent: second, at: 1)))
            #expect(table.past(of: Self.key).isWhole == isWhole)
            #expect(table.past(of: Self.key).programs.isEmpty)
        }
    }
}
