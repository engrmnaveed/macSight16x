// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightExplain
import SightNet
import Testing

/// What demo mode gives the page of each session of the sample day (B7): the session as the Agents list has it, with
/// its commands and its reads.
struct DemoSessionReadingTests {
    /// The sessions the Agents list has at a moment, by what the tests call each (`DemoScenarioTests.label`).
    static func sessions(at moment: Date = Day.now) throws -> [String: OngoingSession] {
        let sessions = try DemoAgentsTests.reading(at: moment).sessions
        return Dictionary(uniqueKeysWithValues: sessions.map { session in
            let name = DemoAgentsTests.name(session.subject)
            guard case let .named(project, _) = session.project else { return (name, session) }
            return ("\(name) in \(project.untrusted)", session)
        })
    }

    /// What demo mode gives for a session at a moment, if anything.
    static func found(_ name: String, at moment: Date) throws -> AgentSessionReading? {
        let session = try #require(sessions()[name]?.subject.session)
        return try DemoAgentsTests.agents().sessionReading(of: session, at: moment)
    }

    static func reading(_ name: String, at moment: Date = Day.now) throws -> AgentSessionReading {
        let reading = try found(name, at: moment)
        return try #require(reading)
    }

    static func began(_ reading: AgentSessionReading) -> [Date]? {
        guard case let .began(began, coverage: .exact) = reading.commands else { return nil }
        return began
    }

    static func reads(_ reading: AgentSessionReading) -> [SensitiveRead]? {
        guard case let .read(reads, coverage: .exact) = reading.files else { return nil }
        return reads
    }

    /// The four of the day: Cursor, an app, has none.
    static let names = [
        "Claude Code in acme-api", "Claude Code in storefront-web", "Codex in infra-scripts", "OpenClaw",
    ]

    @Test func `the sessions of the day are the four, and none is Cursor's`() throws {
        #expect(try Self.sessions().keys.sorted() == Self.names)
    }

    @Test(arguments: names)
    func `each session is the list's own, over the inputs the list adds up`(name: String) throws {
        let reading = try Self.reading(name)
        let list = try DemoAgentsTests.reading()
        let session = try #require(Self.sessions()[name])
        #expect(reading.session.subject == session.subject && reading.session.start == session.start)
        #expect(reading.dayStart == list.dayStart)
        let inputs = try Activity.make().inputs(through: Day.now)
        #expect(reading.inputs.count == inputs.count)
        #expect(Activity.records(reading.inputs) == Activity.records(inputs))
        #expect(reading.connectionsCountedSince == list.connectionsCountedSince)
        #expect(reading.connections == .seen(ProviderCapabilities.demo.coverage, areDecided: true))
    }

    /// The first release's day (`--demo-sampled`): what no look can tell is not known of it, a command between two
    /// looks can have been missed, and no file is seen.
    @Test func `the day the sampler alone sees can know no name, amount or decision, and no file`() throws {
        let agents = try DemoAgents(scenario: Day.scenario, activity: Activity.make(observer: .sampler))
        let id = try #require(Self.sessions()["Claude Code in acme-api"]?.subject.session)
        let reading = try #require(agents.sessionReading(of: id, at: Day.now))
        #expect(reading.connections == .seen(ProviderCapabilities.sampling.coverage, areDecided: false))
        let known = reading.knowledge(of: reading.day(at: Day.now))
        #expect(known == DayKnowledge(names: false, amounts: false, decisions: false))
        guard case let .began(began, coverage) = reading.commands else {
            Issue.record("commands are watched")
            return
        }
        #expect(began.count == 212 && coverage == .sampled && reading.files == .notWatched)
        let whole = try Self.reading("Claude Code in acme-api")
        #expect(whole.knowledge(of: whole.day(at: Day.now))
            == DayKnowledge(names: true, amounts: true, decisions: true))
    }

    /// Glance's open row of a session is made from the list's reading, and its page from its own.
    @Test(arguments: [DemoObserver.everything, .sampler])
    func `the list's reading has a session's day know what its page's does`(_ observer: DemoObserver) throws {
        let agents = try DemoAgents(scenario: Day.scenario, activity: Activity.make(observer: observer))
        let list = agents.reading(at: Day.now)
        #expect(list.sessions.count == 4)
        for session in list.sessions {
            let id = try #require(session.subject.session)
            let page = try #require(agents.sessionReading(of: id, at: Day.now))
            #expect(list.connections == page.connections)
            let day = page.day(at: Day.now)
            #expect(list.knowledge(of: day) == page.knowledge(of: day))
        }
    }

    /// The header of a session's page is its row in the list: whether it works, and the moment its length ends at, by
    /// one rule. Asked for later than the connections were read, neither says that anyone is at work.
    @Test(arguments: [DemoObserver.everything, .sampler])
    func `a session's page has it as the list does, also with the connections behind`(_ observer: DemoObserver) throws {
        let agents = try DemoAgents(scenario: Day.scenario, activity: Activity.make(observer: observer))
        let reading = agents.reading(at: Day.now)
        for late in [0.0, 120, 121, 3600] {
            let moment = Day.now.addingTimeInterval(late)
            let list = ListedDay(reading, at: moment)
            for run in list.runs {
                let id = try #require(run.run.subject.session)
                let page = try ListedDay(#require(agents.sessionReading(of: id, at: Day.now)), at: moment)
                #expect(page.runs == [run] && page.now == list.now && page.isBehind == (late > 120))
                #expect(page.isOfLooks == list.isOfLooks && page.isCurrent == list.isCurrent)
            }
        }
    }

    /// They are the session's in acme-api: the day says of no other that it ran or read anything.
    @Test func `the session of Claude Code ran the guide's 212 commands and read one sensitive file`() throws {
        let reading = try Self.reading("Claude Code in acme-api")
        let began = try #require(Self.began(reading))
        #expect(began.count == 212)
        #expect(began.allSatisfy { $0 > Day.at(9, 12) && $0 <= Day.now })
        #expect(Self.reads(reading)?.map(\.time) == [Day.at(9, 39, 55)])
        for name in Self.names.dropFirst() {
            let other = try Self.reading(name)
            #expect(Self.began(other)?.isEmpty == true && Self.reads(other)?.isEmpty == true, "\(name)")
        }
    }

    @Test func `a moment of the day has what had happened by then`() throws {
        let reading = try Self.reading("Claude Code in acme-api", at: Day.at(9, 26))
        #expect(Self.began(reading)?.max() == Day.at(9, 26))
        #expect(Self.reads(reading)?.isEmpty == true)
    }

    @Test func `a session that is not going on, or is not of the day, has no reading`() throws {
        let before = try Self.found("Claude Code in acme-api", at: Day.at(9, 11))
        let asItBegan = try Self.found("Claude Code in acme-api", at: Day.at(9, 12))
        let unknown = try DemoAgentsTests.agents().sessionReading(of: SessionID(rawValue: UUID()), at: Day.now)
        #expect(before == nil && asItBegan != nil && unknown == nil)
    }

    /// The figures of the lanes add up to the sentence's: 64.4 MB in 50 slices, and 212 commands in 10 stretches.
    @Test func `the lanes of Claude Code's session add up to what its sentence says`() throws {
        let reading = try Self.reading("Claude Code in acme-api")
        let day = reading.day(at: Day.now)
        let traffic = SessionTraffic(reading.inputs, of: day, knowing: reading.knowledge(of: day))
        #expect(traffic.measure == .data && traffic.slices.count == 50)
        var moved: UInt64 = 0
        for slice in traffic.slices {
            guard case let .exact(bytes) = slice.amount else {
                Issue.record("the slice from \(slice.start) is not exact")
                continue
            }
            moved += bytes
        }
        let bytes = day.bytes(of: .person)
        guard case let .exact(sent) = bytes.sent, case let .exact(received) = bytes.received else {
            Issue.record("the day's amounts are not exact")
            return
        }
        #expect(moved == sent + received)
        let commands = try #require(reading.commands(in: day))
        #expect(commands.total == Figure(exactly: 212))
        let counts = commands.stretches.map(\.count)
        #expect(counts.count == 10)
        #expect(counts.compactMap(\.knownValue).reduce(0, +) == 212)
    }
}
