// SPDX-License-Identifier: Apache-2.0

import GRDB
import SightCore
@testable import SightFlows
@testable import SightStore
import Testing

/// Clearing some connections at a time inside the one transaction, so that a long history takes no more memory than a
/// short one (store.md §15.8).
struct FlowScrubPartsTests {
    private static let list = BrowserList(
        bundlePaths: [ObservedString("/Applications/Browser.app")],
        signatures: [BrowserSignature(
            teamIdentifier: "BROWSERTEAM", signingIdentifier: "com.example.browser.helper",
            programName: "browser-helper"
        )] + MadeRoot.browsers.signatures
    ).union(BrowserList(
        bundlePaths: [ObservedString("/Applications/Shared.app")], signer: .team("BROWSERTEAM"), signatures: []
    ))

    /// Everything stored of the connections but their revisions, which say in what order they were cleared.
    private static let flows = """
    SELECT hex(connection), actor, process, destination, remote_unknown, local_unknown, host_unknown, new_for_actor,
      new_for_actor_unknown, new_for_mac, new_for_mac_unknown, first_seen, last_seen, end_time FROM flow ORDER BY id
    """

    /// Some connections of the browser's app, of two of its programs under macOS, one of them with twenty, of another
    /// browser's own program and of somebody else's that this one started, of two browsers' sessions, and of others in
    /// between: another program, and another session of one of the agents. Of each up to six began in one moment.
    private static func stored() async throws -> FlowStoreFixture {
        let fixture = try await FlowStoreFixture.make()
        let browser = try Made.app("/Applications/Browser.app", process: Made.process(4242))
        let helper = try MadeProgram.helper.forSystem(5001)
        let moments = [0, 0, 1, 2, 2, 2, 3, 3, 3, 3, 3, 3, 4, 5, 6, 7, 7, 8, 9, 9]
        for (index, moment) in moments.enumerated() {
            let second = Double(moment) * 40
            let pid = 6000 + Int32(index)
            let who = try [
                browser, helper, MadeProgram.tool.forSystem(pid), MadeRoot.added.tool(pid),
                MadeRoot.addedHonest.tool(pid), MadeRoot.signed.tool(pid),
                Made.app("/Applications/Shared.app", process: PlaceProgram.updater.process(5003)),
                Made.app("/Applications/Shared.app", process: PlaceProgram.tool.process(5004)),
            ]
            for (offset, attribution) in who.enumerated() {
                let number = index * who.count + offset
                var flow = try MadeFlow.seen(1, at: second, to: UInt8(1 + number % 7), attribution)
                flow.identifier = Made.id(number)
                try await fixture.write(flow.opened(fixture.looks))
            }
        }
        try await fixture.write(MadeFlow.seen(200, at: 500, to: 9, MadeProgram.copy.forSystem(5002))
            .opened(fixture.looks))
        try await fixture.rollOnly()
        return fixture
    }

    /// Clears what a scrub does, so many connections at a time. Returns how many were the apps', the programs' and the
    /// sessions'.
    private static func clear(_ count: Int, in fixture: FlowStoreFixture) async throws -> [Int] {
        try await fixture.flows.pool.write { connection in
            var scrub = try FlowScrub(connection, classifier: MadeServices.classifier, room: DiskRoom { nil })
            scrub.rowsAtOnce = count
            return try [scrub.run(list), scrub.runPrograms(list), scrub.runSessions(list)]
        }
    }

    @Test(arguments: [1, 2, 3, 5, 6, 12, 19, 20, 21])
    func `some at a time leave what all at once would`(count: Int) async throws {
        let (parts, whole) = try await (Self.stored(), Self.stored())
        let newest = try await parts.number("SELECT max(rev) FROM flow")
        let cleared = try await Self.clear(count, in: parts)
        #expect(cleared == [40, 21, 40])
        #expect(try await Self.clear(.max, in: whole) == cleared)
        #expect(try await parts.rows(Self.flows) == whole.rows(Self.flows))
        for table in FlowRows.tables where !["flow", "flow_progress"].contains(table) {
            // The public identifiers of an actor and of a session are minted anew in each database.
            let columns = switch table {
            case "actor": "id, hex(key), first_seen, last_seen"
            case "session": "id, actor, root_pid, first_seen"
            default: "*"
            }
            let all = "SELECT \(columns) FROM \(table)"
            // The roll-ups write the rows of one minute in no order.
            func rows(_ fixture: FlowStoreFixture) async throws -> [String] {
                try await fixture.rows(all).map { $0.joined(separator: " ") }.sorted()
            }
            #expect(try await rows(parts) == rows(whole), "\(table)")
        }
        // Each has a revision of its own past every other, so a reader's cursor meets it again.
        #expect(try await parts.number("SELECT count(*) FROM flow WHERE destination = 1 AND rev > \(newest)") == 101)
        #expect(try await parts.number("SELECT count(*) - count(DISTINCT rev) FROM flow") == 0)
        #expect(try await parts.number("SELECT next_rev - max(rev) FROM flow_progress, flow") == 1)
        // Those that are cleared together keep the order they had, which is that of their rows here.
        let ordered = "SELECT actor, id FROM flow WHERE destination = 1 ORDER BY actor"
        #expect(try await parts.rows("\(ordered), rev") == parts.rows("\(ordered), id"))
    }

    /// A clearing can change most pages of a large file. Few of them are held, for as long as it lasts and no longer.
    @Test(arguments: [false, true])
    func `changed pages are written out early while it runs`(fails: Bool) async throws {
        struct MadeUp: Error {}
        let fixture = try await FlowStoreFixture.make()
        let held = try await fixture.flows.pool.write { connection in
            func most() throws -> Int? {
                try Int.fetchOne(connection, sql: "PRAGMA cache_spill")
            }
            var scrub = try FlowScrub(connection, classifier: MadeServices.classifier, room: DiskRoom { nil })
            var held = try [most()]
            do {
                _ = try scrub.clearing { _ in
                    try held.append(most())
                    guard !fails else { throw MadeUp() }
                    return 0
                }
            } catch is MadeUp {}
            return try held + [most()]
        }
        #expect(held == [20000, 5000, 20000])
    }

    /// Nothing is left to do by a second, and it takes no revision.
    @Test func `cleared again nothing changes`() async throws {
        let fixture = try await Self.stored()
        _ = try await Self.clear(3, in: fixture)
        let before = try await fixture.contents()
        #expect(try await Self.clear(3, in: fixture) == [0, 0, 0])
        #expect(try await fixture.contents() == before)
    }
}
