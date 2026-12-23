// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightActorsCore
import SightCore
import SightFlows
@testable import SightStore
import Testing

/// A revision that ends on a browser: where it connected leaves the store with the write that names it (store.md
/// §15.7).
struct FlowStoreForgottenTests {
    private static let browser = Made.appKey("/Applications/Browser.app")

    /// A connection opened with its far end, provisionally another's, and the answer that it is a browser's.
    private struct Case {
        let name: String
        let flow: MadeFlow
        let final: FlowAttribution

        init(_ name: String, _ attribution: FlowAttribution) throws {
            self.name = name
            flow = try MadeFlow.exact(1, attribution)
            final = try Made.app("/Applications/Browser.app", process: Made.process(4242), joinFlags: .revised)
        }

        static func all() throws -> [Case] {
            let process = try Made.process(4242)
            return try [
                Case("a program", Made.attribution(
                    of: .program(path: ObservedString("/opt/example/bin/helper")),
                    process: process,
                    joinFlags: .provisional
                )),
                Case("an agent's session", Made.agent(process: process, joinFlags: .provisional)),
                Case("the browser itself", Made.app(
                    "/Applications/Browser.app",
                    process: process,
                    joinFlags: .provisional
                )),
                Case("nobody known", Made.attribution(
                    of: .notKnown(.notReported),
                    process: process,
                    joinFlags: .provisional
                )),
            ]
        }
    }

    @Test(arguments: [false, true])
    func `a connection revised to a browser keeps nothing of its far end, in any table`(isOver: Bool) async throws {
        for made in try Case.all() {
            let fixture = try await FlowStoreFixture.make()
            try await fixture.ageContactHistory()
            try await fixture.write(made.flow.opened(fixture.exact))
            if isOver {
                var flow = made.flow
                flow.end = try FlowEnd(time: Made.time(6), isExact: true, isInsideGap: false)
                try await fixture.write(flow.updated())
            }
            let before = try await fixture.record(made.flow)
            #expect((before.facts.end != nil) == isOver, "\(made.name)")
            try await fixture.write(made.flow.revised(made.final, keepsFarEnd: false))

            let after = try await fixture.record(made.flow)
            #expect(after.facts == before.facts.farEndNotKept(), "\(made.name)")
            #expect(after.attribution == made.final, "\(made.name)")
            #expect(after.destination == .known(.notKept), "\(made.name)")
            #expect(after.firstContact.forActor == .unknown(.notKept), "\(made.name)")
            #expect(after.firstContact.forMac == .unknown(.notKept), "\(made.name)")
            #expect(after.revision == before.revision + 1, "\(made.name)")
            #expect(await fixture.store.compaction == .owed, "\(made.name)")
            let contacts = try await fixture.rows("SELECT * FROM contact")
            #expect(contacts.isEmpty, "\(made.name)")
            #expect(try await fixture.rows("SELECT id FROM destination") == [["1"]], "\(made.name)")
            let held = try await fixture.contents().values.joined().joined()
            #expect(!held.contains { $0.contains("example.com") || $0.contains("cb007107") }, "\(made.name)")
        }
    }

    /// The write that would keep it is refused whole, whatever the pipeline believed when it made it.
    @Test func `a revision that would keep a listed browser's far end is refused`() async throws {
        for made in try Case.all() where made.name != "the browser itself" {
            let fixture = try await FlowStoreFixture.make()
            try await fixture.store.scrubFarEnds(of: [Self.browser])
            try await fixture.write(made.flow.opened(fixture.exact))
            let before = try await fixture.contents()
            let kept = try made.flow.revised(made.final)
            #expect(try await fixture.refusal(of: kept, browsers: [Self.browser]) == "browserFarEnd", "\(made.name)")
            await #expect(throws: FlowSinkError.refused, "\(made.name)") { try await fixture.write(kept) }
            #expect(try await fixture.contents() == before, "\(made.name)")

            try await fixture.write(made.flow.revised(made.final, keepsFarEnd: false))
            #expect(try await fixture.rows("SELECT count(*) FROM contact") == [["0"]], "\(made.name)")
            #expect(try await fixture.record(made.flow).facts.isFarEndNotKept, "\(made.name)")
        }
    }

    @Test func `a far end not kept is never brought back by a revision that would keep it`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let process = try Made.process(4242)
        let flow = try MadeFlow.exact(1, Made.app(process: process, joinFlags: .provisional))
        try await fixture.write(
            flow.opened(fixture.exact, farEndNotKept: true),
            flow.revised(Made.agent(process: process, joinFlags: .revised))
        )
        let record = try await fixture.record(flow)
        #expect(record.sessionID != nil)
        #expect(try record.facts == flow.facts().farEndNotKept())
        #expect(try await fixture.rows("SELECT count(*) FROM contact") == [["0"]])
    }

    @Test func `a far end that was not known is not kept either, with its host and its local end`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let made = try Case.all()[0]
        var flow = made.flow
        flow.remote = .unknown(.notReported)
        try await fixture.write(flow.opened(fixture.exact), flow.revised(made.final, keepsFarEnd: false))
        #expect(try await fixture.record(flow).facts == flow.facts().farEndNotKept())
    }

    /// What others made there stays, and reads as if the browser had not been there.
    @Test func `others at the place keep what is theirs, and nothing tells of the browser`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.ageContactHistory()
        let helper = AttributedActor.program(path: ObservedString("/opt/example/bin/helper"))
        let flow = try MadeFlow.seen(1, at: 5, Made.attribution(
            of: helper,
            process: Made.process(4242),
            joinFlags: .provisional
        ))
        let own = try MadeFlow.seen(2, at: 20, Made.attribution(of: helper, process: Made.process(900)))
        let mail = try MadeFlow.seen(3, at: 10, Made.app("/Applications/Mail.app", process: Made.process(901)))
        try await fixture.write(
            flow.opened(fixture.looks), mail.opened(fixture.looks), own.opened(fixture.looks)
        )
        let final = try Made.app("/Applications/Browser.app", process: Made.process(4242), joinFlags: .revised)
        try await fixture.write(flow.revised(final, keepsFarEnd: false))

        #expect(try await fixture.rows("""
        SELECT connection, new_for_actor, new_for_mac FROM flow WHERE destination > 1 ORDER BY id
        """).map { Array($0.dropFirst()) } == [["1", "1"], ["1", "0"]], "Mail's is now this Mac's first")
        #expect(try await fixture.rows("""
        SELECT actor.name, contact.first_seen, contact.last_seen
        FROM contact JOIN actor ON actor.id = contact.actor ORDER BY actor.name
        """) == [["Mail", "10.0", "10.0"], ["helper", "20.0", "20.0"]])
        #expect(try await fixture.rows("SELECT first_seen, last_seen FROM destination WHERE id > 1") == [
            ["10.0", "20.0"],
        ])
        #expect(try await Set(fixture.records().map(\.revision)).count == 3, "each change took its own revision")
    }
}
