// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightExplain
import SightNet
import Testing

/// The sample day as the sampling provider alone would see it (`DemoObserver.sampler`): the same programs at the same
/// times, and of their connections an address and a port at each look, nothing else.
struct DemoSampledDayTests {
    let activity: DemoActivity
    let inputs: [BurstGrouper.Input]

    init() throws {
        activity = try Activity.make(observer: .sampler)
        inputs = activity.inputs(through: Day.now)
    }

    /// Whether a look, one every five seconds from midnight to 10:02, falls while a connection was open.
    static func wasOpenAtALook(_ connection: ObservedConnection) -> Bool {
        stride(from: 0, through: Day.now.timeIntervalSince(Day.scenario.dayStart), by: 5).contains { second in
            let look = Day.scenario.dayStart.addingTimeInterval(second)
            return connection.firstSeen <= look && connection.end.map { look < $0.time } ?? true
        }
    }

    /// Whether the process that made a connection runs as the person.
    static func isThePersons(_ connection: ObservedConnection) throws -> Bool {
        guard case let .known(key) = connection.process else { throw ActivityTestFailure.noProcess }
        return try Day.whetherOwnedByPerson(#require(Day.scenario.processes.first { $0.key == key }))
    }

    // MARK: Which connections

    /// Every one of the person's own that was open at a look, and no other: not macOS's, which runs as another
    /// account, not another person's, and not one that came and went between two looks.
    @Test func `it has the person's own connections that a look found`() throws {
        let all = Day.scenario.connections
        let own = try all.filter(Self.isThePersons)
        let found = own.filter(Self.wasOpenAtALook)
        #expect(Set(Activity.everyRecord(inputs).map(\.id)) == Set(found.map(\.id)))
        #expect(Activity.otherAccountRecords(inputs).isEmpty)
        // The day has one of each that it leaves out, or the test above says little.
        #expect(own.count < all.count && found.count < own.count)
    }

    /// Nothing is said of a connection that the sampling provider could not say.
    @Test func `each record has an address, a port and sightings, and nothing more`() {
        let records = Activity.everyRecord(inputs)
        for record in records {
            #expect(record.coverage == ProviderCapabilities.sampling.coverage && record.interval == .seconds(5))
            #expect(record.bytes == .unknown(.notCovered))
            #expect(record.verdict == nil && record.reason == nil && record.hold == nil)
            #expect(record.firstContact.forActor.knownValue == nil && record.firstContact.forMac.knownValue == nil)
            #expect(!record.firstSeenIsStart && record.end?.isExact != true)
            for time in [record.firstSeen, record.lastSeen, record.end?.time].compactMap(\.self) {
                #expect(time.timeIntervalSince(Day.scenario.dayStart).truncatingRemainder(dividingBy: 5) == 0)
            }
            switch record.destination.naming {
            case let .address(address, why):
                #expect(why == .notCovered && record.remote.knownValue?.address == address)
            case let .thisMac(name, port):
                #expect(name == nil && port == record.remote.knownValue.map { .known($0.port) })
            default:
                #expect(record.destination == .ofBrowser && record.remote == .unknown(.notReported))
            }
        }
        #expect(!records.isEmpty)
    }

    // MARK: The day around them

    @Test func `it was only looked at whenever Sight ran, and not watched while it did not`() {
        #expect(Activity.gaps(inputs) == [DemoActivity.absence(from: Day.scenario.dayStart)].compactMap {
            $0.map { StreamGap(stream: .connections, gap: $0) }
        })
        #expect(Activity.looks(inputs) == [
            LookedOnly(from: Day.at(0, 0), to: nil, interval: .seconds(5)),
            LookedOnly(from: Day.at(0, 0), to: Day.at(3, 25), interval: .seconds(5)),
            LookedOnly(from: Day.at(7, 41), to: nil, interval: .seconds(5)),
        ].compactMap(\.self))
    }

    /// Sessions are learned from processes, which are watched all the same, but only at looks: none is seen to start. A
    /// read of a file is not learned of.
    @Test func `its sessions are the day's, and it has no read of a file`() throws {
        let whole = try Activity.make()
        let (starts, seen) = (activity.sessionStarts(through: Day.now), whole.sessionStarts(through: Day.now))
        #expect(starts.map(\.start) == seen.map(\.start) && starts.map(\.subject) == seen.map(\.subject))
        #expect(starts.map(\.project) == seen.map(\.project))
        #expect(starts.map(\.isToTheSecond) == [false, false, false])
        #expect(seen.map(\.isToTheSecond) == [true, true, true])
        #expect(activity.sensitiveReads(through: Day.now).isEmpty)
        #expect(!whole.sensitiveReads(through: Day.now).isEmpty)
    }

    // MARK: As the pages' source

    @Test func `told in parts, the sampled day is the day told at once`() throws {
        let telling = DemoDayTelling(scenario: Day.scenario, activity: activity)
        let whole = telling.tell(from: nil, at: Day.now).inputs
        #expect(whole.coverage == .sampled && whole.isOwnProcessesOnly)
        let guide = try DemoDayTelling(scenario: Day.scenario, activity: Activity.make())
        #expect(!guide.tell(from: nil, at: Day.now).inputs.isOwnProcessesOnly)
        var parts: [LedgerInputs] = []
        for moment in [Day.at(0, 0), Day.at(3, 10, 2), Day.at(3, 30), Day.at(9, 26, 7), Day.at(9, 40, 20), Day.now] {
            parts.append(telling.tell(from: parts.last?.position, at: moment).inputs)
        }
        #expect(parts.dropFirst().allSatisfy { $0.follows != nil && $0.isOwnProcessesOnly })
        #expect(try DemoDayTellingTests.day(parts) == DemoDayTellingTests.day([whole]))
    }

    // MARK: As the source of the agents

    /// Nothing counts what a connection carries, so the day never tells that an agent works or is idle, as Codex is on
    /// the guide's day. With no amounts either the list has the one that began first at its top.
    @Test func `its agents run, and none is said to work or to be idle`() throws {
        let agents = try DemoAgents(scenario: Day.scenario, activity: activity)
        for moment in [Day.at(3, 0), Day.at(7, 41), Day.at(9, 40), Day.now] {
            let reading = agents.reading(at: moment)
            #expect(reading.connectionsCountedSince == .unknown(.notCovered))
            #expect(ListedDay(reading, at: moment).isOfLooks)
        }
        let day = ListedDay(agents.reading(at: Day.now), at: Day.now)
        #expect(day.runs.map { Sentence.agentState($0.run, now: day.now, context: Activity.context).text } == [
            "Running for 1 h 57 min", "Running for 1 h 15 min", "Running for 50 min", "Always on · 19 days",
        ])
        #expect(day.runs.map { Sentence.agentPlace($0.run, context: Activity.context).text } == [
            "\u{201C}infra-scripts\u{201D}", "\u{201C}storefront-web\u{201D} \u{B7} Inside Cursor",
            "\u{201C}acme-api\u{201D}", "No project",
        ])
        // Cursor is an app with an agent inside on this day too.
        #expect(day.today.markedApps.map { DemoAgentsTests.name($0.subject) } == ["Cursor"])
        #expect(try !ListedDay(DemoAgentsTests.reading(), at: Day.now).isOfLooks)
    }

    // MARK: In words

    /// Every address the person's own programs were found at, counted as the scenario has them. Safari's are not kept,
    /// and this Mac's ports are not among them.
    @Test func `the day's sentences say what a day of addresses can`() throws {
        let day = DemoLedgerTests.day(of: inputs)
        let summary = try #require(LedgerSummary(
            day, source: activity.observer.capabilities.coverage.existence, beganAtErase: false,
            context: Activity.context
        ))
        let addresses = try Day.scenario.connections
            .filter { try Self.isThePersons($0) && Self.wasOpenAtALook($0) }
            .filter { Day.scenario.destination(of: $0.id)?.category != .notKept }
            .compactMap(\.remote.knownValue?.address)
            .filter { $0.addressClass == .other }
        #expect(summary.headline?.text
            == "Sight saw this Mac connected to \(Set(addresses).count) different addresses today.")
        #expect(summary.stopped == nil && summary.closing == nil)
        #expect(summary.notes.map(\.text) == [
            "Sight wasn't running from 03:25 to 07:41, so any connections made then may not be counted.",
            "Sight looks every 5 seconds, so short connections can be missed.",
            "Sight can't see lookups on this Mac, so it has no names for these addresses.",
            "Sight can't see yet how much each app sends or receives.",
            "Sight doesn't keep what the apps on your list of browsers are connected to, so those places aren't "
                + "counted.",
        ])
    }
}
