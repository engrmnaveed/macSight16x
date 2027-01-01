// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

/// What a clearing by a list of browsers does where a row is damaged (store.md §15.8). It hides no browser: all that is
/// cleared without the damage is cleared with it. And what is plainly no browser's stays, but for what the damaged row
/// itself is of.
struct FlowStoreDamagedClearingTests {
    // MARK: - Actors

    /// The damage to an actor's row: its mark, its two kinds and its name's mark.
    static let ofActors = [
        "key_truncated = 2", "key_truncated = -1", "key_kind = 99", "key_kind = -1", "kind = 99", "name_truncated = 2",
    ]

    @Test(arguments: ["key_kind", "key_truncated", "kind", "name_truncated"])
    func `a NULL mark on the browser's actor hides no outside helper`(mark: String) async throws {
        let fixture = try await FlowStoreFixture.make()
        let app = try Made.app(PipelineProgram.browserBundle, process: MadeProgram.toolUnread.process(5001))
        try await fixture.write(MadeFlow(1, app).opened(fixture.looks))
        try await fixture.store.runJobs(at: Made.time(180))
        try await FlowStartGateTests.checkTables(fixture.store, places: 1)
        // Even with CHECKs off the column itself refuses NULL. Leave its constraints on the old column.
        try await fixture.damage("""
        ALTER TABLE actor RENAME COLUMN \(mark) TO damaged;
        ALTER TABLE actor ADD COLUMN \(mark) INTEGER;
        """)
        try await fixture.store.scrubFarEnds(of: MadeProgram.browsers)
        #expect(fixture.store.givesFarEnds)
        try await FlowStartGateTests.checkTables(fixture.store, places: 0)
    }

    /// Whose connections are gone by their age leaves contacts, minutes and hours, which no search by program finds.
    @Test(arguments: ofActors, [false, true])
    func `a listed browser is cleared whatever is damaged beside its path`(damage: String, isGone: Bool) async throws {
        let browsed = try await Browsed.make()
        let fixture = browsed.fixture
        try await fixture.store.runJobs(at: Made.time(200))
        let browser = try await browsed.actor("Browser")
        if isGone {
            try await fixture.flows.pool.write { try $0.execute(sql: "DELETE FROM flow WHERE actor = \(browser)") }
        }
        let saysWhere = [
            "flow WHERE destination IS NOT 1", "flow_minute WHERE destination IS NOT 1", "flow_hour WHERE class <> 3",
            "contact WHERE true",
        ].map { "SELECT count(*) FROM \($0) AND actor = \(browser)" }
        for sql in saysWhere.dropFirst(isGone ? 1 : 0) {
            #expect(try await fixture.number(sql) > 0, "\(sql)")
        }
        try await fixture.damage("UPDATE actor SET \(damage) WHERE id = \(browser)")

        let result = try await fixture.store.scrubFarEnds(of: [browsed.browser])
        #expect(result.connections == (isGone ? 0 : 3))
        for sql in saysWhere {
            #expect(try await fixture.number(sql) == 0, "\(sql)")
        }
        let held = try await fixture.contents().values.joined().joined()
        #expect(!held.contains { $0.contains("example.com") || $0.contains("cb007107") })
    }

    @Test(arguments: ofActors)
    func `another app keeps its places whatever is damaged of it`(damage: String) async throws {
        let browsed = try await Browsed.make()
        let fixture = browsed.fixture
        let before = try await fixture.record(MadeFlow(3)).facts
        let other = try await browsed.actor("Other")
        try await fixture.damage("UPDATE actor SET \(damage) WHERE id = \(other)")
        #expect(try await fixture.store.scrubFarEnds(of: [browsed.browser]).connections == 3)
        #expect(try await fixture.number("SELECT count(*) FROM contact WHERE actor = \(other)") == 1)
        // A damaged mark costs the connection in a read. That is no clearing: once it is mended the place is there.
        try await fixture.damage("UPDATE actor SET key_truncated = 0, name_truncated = 0 WHERE id = \(other)")
        #expect(before.remote.isKnown)
        #expect(try await fixture.record(MadeFlow(3)).facts == before)
    }

    // MARK: - Processes

    @Test func `a NULL platform flag cannot hide a renamed macOS browser helper`() async throws {
        let helper = BrowserSignature(
            teamIdentifier: nil, signingIdentifier: "com.example.web-part", programName: "web-part"
        )
        let list = Made.unrelated.union(BrowserList(bundlePaths: [], signatures: [helper]))
        let signing = SigningIdentity(
            signingIdentifier: ObservedString(helper.signingIdentifier), teamIdentifier: nil,
            isPlatformBinary: true, isAdHoc: false, validity: .anchoredToApple
        )
        let copy = try MadeProgram.copy.process(5001).with(signing: .known(signing))
        let fixture = try await FlowStoreFixture.make()
        try await fixture.write(MadeFlow(1, Made.attribution(of: .system, process: copy)).opened(fixture.looks))
        try await fixture.store.runJobs(at: Made.time(180))
        try await FlowStartGateTests.checkTables(fixture.store, places: 1)
        try await fixture.damage("UPDATE process SET platform = NULL")
        try await fixture.store.scrubFarEnds(of: list)
        try await FlowStartGateTests.checkTables(fixture.store, places: 0)
    }

    /// The processes of a store in which each connected once, by number.
    enum Process: Int, CaseIterable {
        /// A listed browser's program under another name, its signature read, and not read.
        case copy = 1, copyUnread
        /// Another program that later stands at that path.
        case successor
        /// A program that is no browser's, its signature read once and twice not.
        case tool, toolUnread, toolUnreadAgain
        /// Two processes of a program that is none either, whose file has the name of a listed browser's.
        case namesake, namesakeAgain

        static let browsers: Set<Process> = [.copy, .copyUnread]

        func made() throws -> FlowAttribution {
            let pid = 5000 + Int32(rawValue)
            let program: MadeProgram = switch self {
            case .copy: .copy
            case .copyUnread: .copyUnread
            case .successor: .successor
            case .tool: .tool
            case .toolUnread, .toolUnreadAgain: .toolUnread
            case .namesake, .namesakeAgain: .namesake
            }
            guard program == .namesake else { return try program.forSystem(pid) }
            let signing = try MadeProgram.tool.process(pid).signing
            return try Made.attribution(of: .system, process: program.process(pid).with(signing: signing))
        }
    }

    /// What is damaged in the row of one process, and which are cleared then.
    struct Damage: CustomTestStringConvertible, Sendable {
        let process: Process
        let change: String
        let cleared: Set<Process>

        var testDescription: String {
            "\(process): \(change)"
        }

        init(_ process: Process, _ change: String, _ cleared: Set<Process>) {
            (self.process, self.change, self.cleared) = (process, change, cleared)
        }
    }

    private static let ofSignatures = [
        "signing_id_truncated = 2", "team_id_truncated = 2", "platform = 2", "ad_hoc = 2", "ad_hoc = -1",
        "validity = 9", "signing_none = 2",
    ]

    static let damages: [Damage] = ofSignatures.flatMap { change in
        [
            Damage(.copy, change, Process.browsers), Damage(.copyUnread, change, Process.browsers),
            Damage(.tool, change, Process.browsers), Damage(.toolUnread, change, Process.browsers),
            // A signature that is damaged vouches for nobody. Without it each of these is in doubt, and it alone.
            Damage(.successor, change, Process.browsers.union([.successor])),
            Damage(.namesake, change, Process.browsers.union([.namesake])),
        ]
    } + Process.allCases.flatMap { process in
        // The path of an unread program that may have been cut may be a browser's, and with it every unread program's
        // there. So it is for a mark that says so.
        let isInDoubt = process == .toolUnread || process == .toolUnreadAgain
        let cleared = isInDoubt ? Process.browsers.union([.toolUnread, .toolUnreadAgain]) : Process.browsers
        return [
            Damage(process, "path_truncated = 1", cleared), Damage(process, "path_truncated = 2", cleared),
            Damage(process, "path_truncated = -1", cleared), Damage(process, "name_truncated = 2", Process.browsers),
        ]
    } + [
        Damage(.tool, "path_truncated = 2, platform = 2", Process.browsers.union([.tool])),
        Damage(.tool, "path_truncated = 2, validity = 9", Process.browsers.union([.tool])),
        Damage(.copy, "path_truncated = 2, platform = 2, validity = 9", Process.browsers),
    ]

    @Test(.serialized, arguments: damages)
    func `a damaged process hides no browser, and costs no other program its places`(damage: Damage) async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.ageContactHistory()
        try await fixture.store.write(FlowBatch(changes: Process.allCases.map { process in
            let number = UInt8(process.rawValue)
            return try MadeFlow.seen(number, at: Double(number), to: number, process.made()).opened(fixture.looks)
        }))
        try await fixture.damage("UPDATE process SET \(damage.change) WHERE pid = \(5000 + damage.process.rawValue)")
        let result = try await fixture.store.scrubFarEnds(of: MadeProgram.browsers)
        let cleared = try await fixture.rows("""
        SELECT process.pid - 5000 FROM flow JOIN process ON process.id = flow.process WHERE flow.destination = 1
        """).compactMap { $0.first.flatMap { Int($0) }.flatMap(Process.init) }
        #expect(Set(cleared) == damage.cleared)
        #expect(result.connections == damage.cleared.count)
        #expect(try await fixture.store.clearPrograms() == nil, "nothing is left to find")
    }

    /// Any number of processes nobody read can be at one path. What a clearing takes away it takes for good.
    @Test(arguments: ["path_truncated = 2", "platform = NULL", "ad_hoc = NULL", "validity = NULL"] + ofSignatures)
    func `a program that is no browser's keeps all of its places but one process's`(change: String) async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.store.write(FlowBatch(changes: (UInt8(1) ... 40).map { number in
            let program = number == 1 ? MadeProgram.tool : .toolUnread
            return try MadeFlow.seen(number, at: Double(number), to: number, program.forSystem(5000 + Int32(number)))
                .opened(fixture.looks)
        }))
        try await fixture.store.runJobs(at: Made.time(200))
        let saysWhere = "SELECT (SELECT count(*) FROM flow_minute WHERE destination IS NOT 1)"
            + " + (SELECT count(*) FROM flow_hour WHERE class <> 3)"
        let before = try await fixture.number(saysWhere)
        try await fixture.damage("UPDATE process SET \(change) WHERE pid = 5001")
        #expect(try await fixture.store.scrubFarEnds(of: MadeProgram.browsers).connections == 0)
        #expect(try await fixture.number(saysWhere) == before && before > 0)
    }

    // MARK: - Sessions

    private static let ofPrograms = [
        "root_path_truncated = 2", "root_signing_id_truncated = 2", "root_team_id_truncated = 2", "root_platform = 2",
        "root_ad_hoc = 2", "root_validity = 9", "root_signing_none = 2", "root_signing_none = 1",
    ]

    /// Of a session the program is asked about, and nothing else on its row. One that cannot be read whole vouches for
    /// nothing, and costs its session alone.
    @Test(arguments: ofPrograms + ["rule = 9", "kind = 9", "chain_complete = 2", "project_none = 2"], [1, 2])
    func `a damaged session hides no browser, and costs no other session its places`(
        change: String,
        damaged: Int
    ) async throws {
        let fixture = try await FlowStoreFixture.make()
        // The first is a browser's, by the signature of its program.
        try await fixture.store.write(FlowBatch(changes: (1 ... 3).map { number in
            let root = Made.root(4000 + Int32(number))
            let ofBrowser = Made.signing("com.example.browser.helper", team: "BROWSERTEAM")
            let signing = number == 1 ? ofBrowser : Made.rootSigning
            let agent = try Made.agent(
                root, program: Made.program(of: root, signing: .known(signing)),
                process: Made.process(5000 + Int32(number))
            )
            return try MadeFlow.seen(UInt8(number), at: Double(number), to: UInt8(number), agent).opened(fixture.looks)
        }))
        try await fixture.damage("UPDATE session SET \(change) WHERE root_pid = \(4000 + damaged)")
        try await fixture.store.scrubFarEnds(of: MadeProgram.browsers)
        let cleared = try await fixture.rows("""
        SELECT session.root_pid - 4000 FROM flow JOIN session ON session.id = flow.session
        WHERE flow.destination = 1 ORDER BY 1
        """).compactMap { $0.first.flatMap { Int($0) } }
        #expect(cleared == (Self.ofPrograms.contains(change) && damaged == 2 ? [1, 2] : [1]))
    }
}
