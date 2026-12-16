// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightExplain
import SightNet
import Testing

/// What the sample day holds beside the scenario's connections (views.md §13.12): the read of the credentials file at
/// 09:39:55, the far end of every connection, and one connection of another account's program, with its address and no
/// site name, between the guide's rows.
struct DemoActivityEventsTests {
    // MARK: - The read of the credentials file

    @Test func `the read of the credentials file is Claude Code's at 09:39:55, and nothing before it`() throws {
        let activity = try Activity.make()
        #expect(activity.sensitiveReads(through: Day.at(9, 39, 54)).isEmpty)
        let reads = activity.sensitiveReads(through: Day.at(9, 39, 55))
        let read = try #require(reads.first)
        #expect(reads.count == 1)
        #expect(read.thing == .awsCredentials)
        #expect(read.time == Day.at(9, 39, 55))
        #expect(read.subject.kind == .agent)
        #expect(read.subject.session != nil, "an agent that has a session")
        #expect(activity.sensitiveReads(through: Day.now) == reads)
    }

    /// The same actor and session its connections and its session start name, so a row reads as Claude Code's.
    @Test func `the read names the subject its connections and its session start name`() throws {
        let activity = try Activity.make()
        let read = try #require(activity.sensitiveReads(through: Day.now).first)
        let start = try #require(
            activity.sessionStarts(through: Day.now).first { $0.subject.id == read.subject.id }
        )
        #expect(start.subject == read.subject)
        let record = try #require(
            Activity.records(activity.inputs(through: Day.now)).first { $0.subject.id == read.subject.id }
        )
        #expect(record.subject == read.subject)
    }

    /// The guide: "12 seconds earlier it read your AWS credentials file" (§8, "The hold, in full"): the read is 12
    /// seconds before the hold's first sighting.
    @Test func `the read is 12 seconds before the hold`() throws {
        let activity = try Activity.make()
        let read = try #require(activity.sensitiveReads(through: Day.now).first)
        let hold = try #require(
            Activity.records(activity.inputs(through: Day.now)).first { $0.hold != nil }
        )
        #expect(hold.firstSeen.timeIntervalSince(read.time) == 12)
    }

    @Test func `the read is worded as the copy guide has it, and as B4's row`() throws {
        let activity = try Activity.make()
        let read = try #require(activity.sensitiveReads(through: Day.now).first)
        let row = EventRow(read, context: Activity.context)
        #expect(row.sentence.text == "Claude Code read your AWS credentials file.")
        #expect(row.what.text == "Read your AWS credentials file")
        #expect(row.actor.text == "Claude Code")
        #expect(row.verdict == .notAConnection)
    }

    // MARK: - The far end of every connection

    @Test func `every input carries the far end the scenario's record has, and the demo's own what it states`() throws {
        let activity = try Activity.make()
        let pairs = try Activity.pairs(activity)
        #expect(pairs.count > 600)
        for (change, record) in pairs {
            let expected = try #require(change.event.record?.remote)
            #expect(record.remote == expected, "\(record.id)")
        }
    }

    /// An address-only destination names the far end's address, as `ConnectionActivity` demands.
    @Test func `a destination that is an address alone is the far end's address`() throws {
        let activity = try Activity.make()
        for record in Activity.everyRecord(activity.inputs(through: Day.now)) {
            guard case let .address(address, _) = record.destination.naming,
                  case let .known(remote) = record.remote else { continue }
            #expect(address.ipv4MappedAsIPv4 == remote.address.ipv4MappedAsIPv4)
        }
    }

    // MARK: - Another account's connection

    @Test func `another account's program is in the day from 09:48:10, and not before`() throws {
        let activity = try Activity.make()
        #expect(Activity.otherAccountRecords(activity.inputs(through: Day.at(9, 48, 9))).isEmpty)
        let open = Activity.otherAccountRecords(activity.inputs(through: Day.at(9, 48, 10)))
        #expect(open.count == 1 && open.first?.end == nil)
        let ended = Activity.otherAccountRecords(activity.inputs(through: Day.now))
        #expect(ended.count == 2 && ended.last?.end?.time == Day.at(9, 48, 13))
        #expect(Set(ended.map(\.id)).count == 1, "one connection, reported open and then ended")
        // It is the same later: nothing after the day's end.
        #expect(Activity.otherAccountRecords(activity.inputs(through: Day.now.addingTimeInterval(3600))) == ended)
    }

    /// Decision 62: its address and no site name, no claim, and nothing that names a service or a category.
    @Test func `it has its address and no site name`() throws {
        let activity = try Activity.make()
        let records = Activity.otherAccountRecords(activity.inputs(through: Day.now))
        #expect(!records.isEmpty)
        for record in records {
            #expect(record.subject.account == .another)
            #expect(record.destination.claim == nil)
            #expect(record.destination.category == nil && !record.destination.ownerKnown)
            guard case let .address(address, _) = record.destination.naming else {
                Issue.record("another account's connection is named by more than its address")
                continue
            }
            #expect(address == .ipv4(192, 0, 2, 17))
            #expect(record.remote == .known(Endpoint(address: .ipv4(192, 0, 2, 17), port: 443)))
        }
    }

    /// The program is a program, not an agent and not an app: no session, no registry entry, a made-up name.
    @Test func `the program is a made-up one with no session`() throws {
        let activity = try Activity.make()
        let record = try #require(Activity.otherAccountRecords(activity.inputs(through: Day.now)).first)
        #expect(record.subject.kind == .program)
        #expect(record.subject.session == nil)
        #expect(record.subject.name == .observed(ObservedString("sync-helper")))
        let others = Set(Activity.records(activity.inputs(through: Day.now)).map(\.subject.id))
        #expect(!others.contains(record.subject.id), "an actor of its own")
        let scenarioIDs = Set(Activity.records(activity.inputs(through: Day.now)).map(\.id))
        #expect(!scenarioIDs.contains(record.id), "a connection of its own: no other shares its identifier")
    }

    /// It passes with no scope, as an app does, and is no first contact: nothing is held, stopped or noted for it.
    @Test func `nothing follows from it being another account's`() throws {
        let activity = try Activity.make()
        for record in Activity.otherAccountRecords(activity.inputs(through: Day.now)) {
            #expect(record.verdict == .pass && record.reason == .noScope)
            #expect(record.hold == nil)
            #expect(record.firstContact.forActor == .known(false))
        }
    }

    /// It reads as the guide's rows do around it: a line of its own, which neither joins another's nor changes the
    /// guide's rows, and the 4× row says whose it is.
    @Test func `its burst reads as another account's, over its address`() throws {
        let activity = try Activity.make()
        let bursts = BurstGrouper.group(activity.inputs(through: Day.now))
        let burst = try #require(bursts.first { $0.subject.account == .another })
        #expect(bursts.filter { $0.subject.account == .another }.count == 1)
        let row = try #require(ConnectionRow(burst, session: nil, context: Activity.context))
        #expect(row.destination.title.text == "Another account on this Mac")
        #expect(row.destination.detail?.text == "192.0.2.17")
        let fields = row.detail
        #expect(fields.account?.text == "Another account on this Mac")
        #expect(fields.host?.text == "192.0.2.17")
        #expect(fields.port == "443")
        #expect(fields.tool == nil)
        #expect(row.verdict.text == "Allowed")
        #expect(row.sent.text == "12 KB" && row.received.text == "48 KB")
    }

    /// Nothing about the Mac: the fixture is made-up data.
    @Test func `the fixture's names and addresses are made up`() {
        for connection in SampleDay.otherAccountConnections {
            #expect(connection.program == "sync-helper")
            // 192.0.2.0/24 is reserved for documentation (RFC 5737).
            #expect(connection.remote.address.octets.starts(with: [192, 0, 2]))
        }
        #expect(SampleDay.reads.map(\.actor) == ["Claude Code"])
    }
}
