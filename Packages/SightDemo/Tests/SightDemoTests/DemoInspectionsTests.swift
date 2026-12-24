// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightDemo
@testable import SightExplain
import SightNet
import Testing

/// The sample day's connections as the inspector reads them: the 09:40 hold against B10 and the copy guide's "The hold,
/// in full", a destination's list, bounded and newest first, and nothing the product could not know.
struct DemoInspectionsTests {
    /// The day read once, for every test.
    struct Read {
        let inspections: DemoInspections
        /// Every connection as it stood at the day's now, in the order it was first seen.
        let records: [ConnectionActivity]

        init() throws {
            let activity = try Activity.make()
            inspections = DemoInspections(scenario: Day.scenario, activity: activity)
            var last: [ConnectionID: ConnectionActivity] = [:]
            var order: [ConnectionID] = []
            for record in Activity.everyRecord(activity.inputs(through: Day.now)) {
                let earlier = last.updateValue(record, forKey: record.id)
                if earlier == nil {
                    order.append(record.id)
                }
            }
            records = order.compactMap { last[$0] }
        }

        /// The connection the person kept stopped.
        func held() throws -> ConnectionActivity {
            try #require(records.first { $0.hold != nil }, "the day has no hold")
        }

        /// Every connection to npm, in the order it was first seen.
        var npm: [ConnectionActivity] {
            records.filter { record in
                guard case let .service(key, _, _) = record.destination.naming else { return false }
                return key.rawValue == "npm"
            }
        }

        /// Whether the actors' table says a browser made it, read from the scenario and not from the record.
        func isBrowsers(_ record: ConnectionActivity) -> Bool {
            guard case let .known(process) = Day.scenario.connections.first(where: { $0.id == record.id })?.process,
                  let actor = Day.scenario.actor(of: process)
            else { return false }
            return SampleDay.actorRows.contains { $0.isBrowser && $0.name == actor.name.untrusted }
        }
    }

    /// What the inspector says at a moment, with the day's gaps in observing by then.
    static func content(
        _ inspection: ConnectionInspection,
        at now: Date = Day.now,
        in day: Read
    ) throws -> InspectorContent {
        try #require(InspectorContent(
            inspection,
            gaps: day.inspections.gaps(through: now),
            at: DemoActivity.watermark(at: now),
            context: Activity.context
        ))
    }

    /// A field's lines as they are drawn, with the note under each after " / ".
    static func lines(_ content: InspectorContent, _ id: InspectorField.ID) throws -> [String] {
        let all = InspectorFields.Section.allCases.flatMap { content.fields[$0] }
        let field = try #require(all.first { $0.id == id }, "no field \(id)")
        return field.lines.map { line in
            [line.text, line.note].compactMap { $0?.reading(.styled).text }.joined(separator: " / ")
        }
    }

    // MARK: The hold

    /// B10's connection as demo mode has it. The departures from the frame, each because the sample day does not have
    /// it: no `zsh` in the chain and no start of it, no path and no signer (the lead's ruling Q10 on M2-13), and
    /// "Connection" where the frame reads a name from DNS and TLS (Q11).
    @Test func `the 09:40 hold reads as B10 and the guide's hold in full have it`() throws {
        let day = try Read()
        let inspection = try #require(try day.inspections.inspect(day.held().id, through: Day.now))
        let content = try Self.content(inspection, in: day)
        let nodes = content.path.nodes.map { [$0.title, $0.caption].map { $0?.reading(.styled).text } }
        #expect(nodes == [
            ["Claude Code", "acme-api"],
            ["curl", "PID 48213"],
            ["files.drop.example", "name"],
            ["203.0.113.77:443", "address and port"],
        ])
        #expect(content.summary.text == "Claude Code, through curl, tried to send 1.2 MB to files.drop.example. "
            + "Sight held the connection and you kept it stopped. Nothing was sent.")
        #expect(try Self.lines(content, .actor) == ["Claude Code"])
        #expect(try Self.lines(content, .session) == ["acme-api · started 09:12"])
        #expect(try Self.lines(content, .process) == ["Not known"])
        #expect(try Self.lines(content, .pid) == ["48213"])
        #expect(try Self.lines(content, .signedBy) == ["Not known"])
        #expect(try Self.lines(content, .parentChain) == [
            "← Claude Code 47102",
            "← Terminal 611 / Sight doesn't know what started the last one.",
        ])
        #expect(try Self.lines(content, .host) == ["files.drop.example"])
        #expect(try Self.lines(content, .nameFrom) == ["Connection"])
        #expect(try Self.lines(content, .addressAndPort) == ["203.0.113.77:443"])
        #expect(try Self.lines(content, .owner) == ["Not known"])
        #expect(try Self.lines(content, .category) == ["Unrecognized"])
        #expect(try Self.lines(content, .firstSeen) == ["New today, 09:40:07 / for this agent and for this Mac"])
        #expect(try Self.lines(content, .sent) == ["0 bytes of 1.2 MB / The upload never left this Mac."])
        #expect(try Self.lines(content, .received) == ["0 bytes"])
        #expect(try Self.lines(content, .heldFor) == ["24 seconds"])
    }

    /// While the person had not answered, the inspector said so and had no end for the hold.
    @Test func `the hold is inspected as it stood while it waited`() throws {
        let day = try Read()
        let moment = Day.at(9, 40, 19)
        let inspection = try #require(try day.inspections.inspect(day.held().id, through: moment))
        let content = try Self.content(inspection, at: moment, in: day)
        #expect(content.path.verdict == .held)
        #expect(try Self.lines(content, .heldFor) == ["12 seconds so far"])
        #expect(try day.inspections.inspect(day.held().id, through: Day.at(9, 40, 6)) == nil)
    }

    // MARK: Every connection

    @Test func `every connection of the day can be inspected and has words for every field`() throws {
        let day = try Read()
        for record in day.records {
            let inspection = try #require(try day.inspections.inspect(record.id, through: Day.now))
            #expect(inspection.connection == record)
            let content = try Self.content(inspection, in: day)
            let fields = InspectorFields.Section.allCases.flatMap { content.fields[$0] }
            #expect(fields.allSatisfy { field in
                !field.lines.isEmpty && field.lines.allSatisfy { !$0.text.text.isEmpty }
            })
        }
        #expect(try day.inspections.inspect(ConnectionID(), through: Day.now) == nil)
    }

    /// `../decisions.md` #98: who made it, when and how much, and nothing of either end, though the scenario has both.
    @Test func `a browser's connections are inspected, and say of where they went that it is not kept`() throws {
        let day = try Read()
        let browsers = day.records.filter(day.isBrowsers)
        #expect(browsers.count == 8)
        for record in browsers {
            let inspection = try #require(try day.inspections.inspect(record.id, through: Day.now))
            #expect(!inspection.local.isKnown && !inspection.connection.remote.isKnown)
            let content = try Self.content(inspection, in: day)
            #expect(try Self.lines(content, .actor) == ["Safari"])
            #expect(try Self.lines(content, .pid) != ["Not known"])
            #expect(content.fields.place.map(\.id) == [.host, .addressAndPort, .firstSeen])
            for id in content.fields.place.map(\.id) {
                #expect(try Self.lines(content, id) == ["Not kept"])
            }
            #expect(try Self.lines(content, .received) != ["Not known"])
        }
    }

    /// Hard rule 8 and the lead's ruling Q16: a sample process has no path and no signer, no destination has a date
    /// the day does not hold, and a session that began before the day has no start.
    @Test func `an inspection holds nothing the sample tables do not`() throws {
        let day = try Read()
        for record in day.records {
            let inspection = try #require(try day.inspections.inspect(record.id, through: Day.now))
            #expect(inspection.firstSightings.forActor.knownValue == nil)
            #expect(inspection.firstSightings.forMac.knownValue == nil)
            guard case let .known(chain) = inspection.processes else { continue }
            for process in [chain.process] + chain.parents {
                #expect(process.path.knownValue == nil)
                #expect(process.signing.knownValue == nil)
                #expect(Day.scenario.processes.contains { $0.key == process.key })
            }
        }
        let bot = try #require(day.records.first { $0.subject.kind == .bot }, "the day has no bot")
        let inspection = try #require(try day.inspections.inspect(bot.id, through: Day.now))
        #expect(inspection.session == .unknown(.notReported))
        #expect(try Self.lines(Self.content(inspection, in: day), .session) == ["Not known"])
    }

    @Test func `a service's owner is the knowledge base's`() throws {
        let day = try Read()
        let npm = try #require(day.npm.last)
        let content = try Self.content(#require(try day.inspections.inspect(npm.id, through: Day.now)), in: day)
        #expect(try Self.lines(content, .owner) == ["GitHub"])
        #expect(try Self.lines(content, .category) == ["Package registries"])
    }

    /// `../decisions.md` #62 a: the other account's connection, by its address alone.
    @Test func `another account's connection has no process, and is in no list of the person's`() throws {
        let day = try Read()
        let other = try #require(day.records.first { $0.subject.account == .another })
        let inspection = try #require(try day.inspections.inspect(other.id, through: Day.now))
        #expect(!inspection.processes.isKnown)
        #expect(inspection.actorProcess == nil)
        let content = try Self.content(inspection, in: day)
        #expect(content.path.nodes.map(\.title.text) == [
            "Another account on this Mac", "Name not shown", "192.0.2.17:443",
        ])
        #expect(!content.summary.text.contains("sync-helper"))
        #expect(try Self.lines(content, .firstSeen) == ["Not known"], "its record says there was one before")
        let persons = day.inspections.connections(to: other.destination, through: Day.now, limit: 10)
        #expect(persons.isEmpty)
        let others = day.inspections.connections(
            to: other.destination, of: .another, through: Day.now, limit: 10
        )
        #expect(others.map(\.id) == [other.id])
    }

    // MARK: A destination's list

    /// Against the plain way to answer: every connection of the day, filtered.
    @Test func `a destination's connections are listed newest first, as they stood, up to the limit`() throws {
        let day = try Read()
        let all = day.npm.filter { $0.subject.account == .person }
        let npm = try #require(all.last).destination
        #expect(all.count > 40)
        let newest = Array(all.reversed())
        for limit in [0, 1, 7, 41, 100] {
            let listed = day.inspections.connections(to: npm, through: Day.now, limit: limit)
            #expect(listed == Array(newest.prefix(limit)), "limit \(limit)")
        }
        #expect(day.inspections.connections(to: npm, through: Day.now, limit: -1).isEmpty)
        #expect(day.inspections.connections(to: npm, through: Day.now, limit: .max).count
            == min(all.count, DemoInspections.mostConnections))
        for moment in [Day.at(9, 14, 20), Day.at(9, 14, 2), Day.at(0, 0)] {
            let listed = day.inspections.connections(to: npm, through: moment, limit: 200)
            #expect(Set(listed.map(\.id)) == Set(all.filter { $0.firstSeen <= moment }.map(\.id)), "\(moment)")
            #expect(listed.allSatisfy { ($0.end?.time ?? $0.lastSeen) <= moment }, "\(moment)")
        }
    }

    /// A service that Safari reached too lists the other actors' connections alone, with no word that it did.
    @Test func `a browser's connections are in the list of what is not kept, and in no other`() throws {
        let day = try Read()
        let browsers = Set(day.records.filter(day.isBrowsers).map(\.id))
        #expect(!browsers.isEmpty)
        let notKept = day.inspections.connections(
            to: .ofBrowser,
            through: Day.now,
            limit: DemoInspections.mostConnections
        )
        #expect(Set(notKept.map(\.id)) == browsers)
        #expect(day.inspections.connections(to: .notKept, through: Day.now, limit: 1).isEmpty)
        for record in day.records where record.destination != .ofBrowser {
            let listed = day.inspections.connections(
                to: record.destination,
                of: record.subject.account,
                through: Day.now,
                limit: DemoInspections.mostConnections
            )
            #expect(browsers.isDisjoint(with: listed.map(\.id)))
            #expect(listed.contains { $0.id == record.id })
        }
    }
}
