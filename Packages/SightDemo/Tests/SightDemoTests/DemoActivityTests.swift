// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightDemo
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// The sample day as the timeline's inputs (`DemoActivity`): who made each connection and through what, and what the
/// policy did with it, stated as data and checked here against the scenario.
struct DemoActivityTests {
    // MARK: - Every input is accepted

    @Test func `every change of the day becomes an input that ConnectionActivity accepts`() throws {
        let activity = try Activity.make()
        let records = Activity.records(activity.inputs(through: Day.now))
        let changes = Day.scenario.connectionChanges
        #expect(changes.count > 600)
        #expect(records.count == changes.count)
        #expect(records.map(\.id) == changes.compactMap(\.event.record?.id))
    }

    @Test func `the inputs are made with no registry and with a suffix list that was not read`() throws {
        let changes = Day.scenario.connectionChanges.count
        for activity in try [Activity.make(registry: nil), Activity.make(suffixes: .notRead)] {
            #expect(Activity.records(activity.inputs(through: Day.now)).count == changes)
        }
    }

    @Test func `each input carries its record's facts as the stream reported them`() throws {
        for (change, record) in try Activity.pairs(Activity.make())
            where record.coverage != ProviderCapabilities.sampling.coverage
        {
            let observed = try #require(change.event.record)
            #expect(record.direction == observed.direction)
            #expect(record.bytes == observed.bytes)
            #expect(record.firstSeen == observed.firstSeen)
            #expect(record.firstSeenIsStart == observed.firstSeenIsStart)
            #expect(record.lastSeen == observed.lastSeen)
            #expect(record.end == observed.end)
            #expect(record.coverage == ProviderCapabilities.demo.coverage)
            #expect(record.interval == nil)
        }
    }

    /// OpenClaw's 03:10 check, its connections to Gmail and Telegram, reads as the sampling provider sees it, with no
    /// counts (the lead's ruling D4 on M2-11), and no other connection does. Their records carry no bytes, so nothing
    /// is lost from the day's totals by reading them so (`DemoTrafficTotalsTests`).
    @Test func `only OpenClaw's 03:10 connections read as the sampling provider sees them`() throws {
        let pairs = try Activity.pairs(Activity.make())
        let sampled = pairs.filter { $0.record.coverage == ProviderCapabilities.sampling.coverage }
        #expect(Set(sampled.map(\.record.id)).count == 3)
        for (change, record) in sampled {
            let observed = try #require(change.event.record)
            #expect(try Activity.actor(of: change).name.untrusted == "OpenClaw")
            #expect(Day.clockText(record.firstSeen) == "03:10")
            #expect(["Gmail", "Telegram"].contains(Day.scenario.destination(of: record.id)?.service))
            #expect(observed.bytes == .known(ByteCounts(sent: 0, received: 0)))
            #expect(record.bytes == .unknown(.notCovered))
            #expect(record.direction == observed.direction)
            #expect(record.firstSeen == observed.firstSeen)
            #expect(!record.firstSeenIsStart)
            #expect(record.lastSeen == observed.lastSeen)
            #expect(record.end?.time == observed.end?.time)
            #expect(record.end.map(\.isExact) != true)
            #expect(record.interval == ProviderCapabilities.sampling.interval)
            #expect(record.verdict == .pass)
            #expect(record.reason == .inScope)
            #expect(record.firstContact.forActor == .known(false))
        }
    }

    // MARK: - Who made it

    @Test func `an actor's first process is the subject, and any other process a tool it ran`() throws {
        var tools: Set<String> = []
        for (change, record) in try Activity.pairs(Activity.make()) {
            let actor = try Activity.actor(of: change)
            let process = try Activity.process(of: change)
            #expect(record.subject.id == actor.id)
            if process.key == actor.processes.first {
                #expect(record.tool == .subjectItself)
            } else {
                let name = try #require(process.name.knownValue)
                #expect(record.tool == .named(name))
                tools.insert(name.untrusted)
            }
        }
        #expect(tools == ["git", "npm", "psql", "curl", "npx"])
    }

    @Test func `agents and apps the registry lists are named by its entries, and every other actor as observed`(
    ) throws {
        let activity = try Activity.make()
        var seen: [String: Subject] = [:]
        for (change, record) in try Activity.pairs(activity) {
            try seen[Activity.actor(of: change).name.untrusted] = record.subject
        }
        // Terminal, which Claude Code and Codex run in, makes no connection of its own.
        #expect(Set(seen.keys) == Set(Day.scenario.actors.map(\.name.untrusted)).subtracting(["Terminal"]))
        for (name, key) in [("Claude Code", "claude-code"), ("Cursor", "cursor"), ("Codex", "codex")] {
            let subject = try #require(seen[name])
            guard case let .registered(entry) = subject.name else {
                Issue.record("\(name) is not named by the registry")
                continue
            }
            #expect(entry.key.rawValue == key)
            #expect(subject.kind == (name == "Cursor" ? .app : .agent))
            #expect(subject.basis.rule == entry.rules.map(\.kind).max())
        }
        #expect(try #require(seen["OpenClaw"]).name == .observed(ObservedString("OpenClaw")))
        #expect(try #require(seen["OpenClaw"]).kind == .bot)
        for app in ["Safari", "Slack", "Mail", "Spotify", "Xcode"] {
            #expect(try #require(seen[app]).name == .observed(ObservedString(app)))
            #expect(try #require(seen[app]).kind == .app)
        }
        let macOS = try #require(seen["macOS"])
        #expect(macOS.kind == .system)
        #expect(macOS.name == .unnamed)
        #expect(seen.values.allSatisfy { $0.basis.strength == .observed })
    }

    @Test func `with no registry, every agent is named as observed`() throws {
        for record in try Activity.records(Activity.make(registry: nil).inputs(through: Day.now)) {
            if case .registered = record.subject.name {
                Issue.record("a subject is named by a registry that was not given")
            }
            #expect(record.subject.basis.rule == nil)
        }
    }

    @Test func `agents and bots have a session for each project, whose root runs, and apps and macOS none`() throws {
        var sessions: [String: Set<SessionID?>] = [:]
        for (change, record) in try Activity.pairs(Activity.make()) {
            let actor = try Activity.actor(of: change)
            sessions[DemoScenarioTests.label(actor), default: []].insert(record.subject.session)
            if actor.kind == .agent || actor.kind == .bot {
                #expect(record.subject.session != nil)
                #expect(record.subject.basis.sessionRootRunning == .known(true))
            } else {
                #expect(record.subject.session == nil)
            }
        }
        #expect(sessions.values.allSatisfy { $0.count == 1 })
        let distinct = Set(sessions.values.compactMap { $0.first.flatMap(\.self) })
        #expect(distinct.count == 4)
    }

    // MARK: - Holds, verdicts and first contacts

    @Test func `the upload is held while it waits, and kept stopped at its end`() throws {
        let held = try Activity.pairs(Activity.make()).filter { $0.record.hold != nil }
        #expect(held.map(\.record.tool) == [.named(ObservedString("curl")), .named(ObservedString("curl"))])
        let (waiting, kept) = (held[0].record, held[1].record)
        #expect(waiting.id == kept.id)
        #expect(waiting.end == nil)
        #expect(waiting.verdict == .hold)
        #expect(waiting.reason == .scored)
        #expect(waiting.hold?.outcome == .waiting)
        #expect(waiting.hold?.attempted == .known(1_200_000))
        #expect(kept.end?.time == Day.at(9, 40, 31))
        #expect(kept.verdict == .stop)
        #expect(kept.reason == .scored)
        #expect(kept.hold?.outcome == .keptStoppedByYou)
        #expect(kept.hold?.id == waiting.hold?.id)
        #expect(kept.hold?.attempted == .known(1_200_000))
        #expect(waiting.firstSeen == Day.at(9, 40, 7))
        for record in [waiting, kept] {
            #expect(record.firstContact.forActor == .known(true))
            #expect(record.firstContact.forMac == .known(true))
        }
    }

    @Test func `the tool's first contact with the telemetry is noted as new`() throws {
        let noted = try Activity.pairs(Activity.make()).filter { $0.record.verdict == .note }
        #expect(!noted.isEmpty)
        for (change, record) in noted {
            #expect(try Activity.process(of: change).name == .known(ObservedString("npx")))
            #expect(record.reason == .scored)
            #expect(record.firstContact.forActor == .known(true))
            #expect(record.firstContact.forMac == .known(true))
            #expect(record.hold == nil)
            #expect(Day.scenario.destination(of: record.id)?.service == "Toolchain telemetry")
        }
    }

    @Test func `every other connection passed: in scope for an agent or a bot, with no scope for an app or macOS`(
    ) throws {
        for (change, record) in try Activity.pairs(Activity.make())
            where record.hold == nil && record.verdict != .note
        {
            let actor = try Activity.actor(of: change)
            #expect(record.verdict == .pass)
            let expected: ReasonCode = actor.kind == .agent || actor.kind == .bot ? .inScope : .noScope
            #expect(record.reason == expected, "\(actor.name.untrusted)")
        }
    }

    /// The first contacts stated on the traffic agree with the destinations the scenario says are new today: each is
    /// the first connection of the day to such a destination, and no other connection is one. Whether a connection was
    /// one is not known where its destination is not kept.
    @Test func `first contacts are the first connection to each destination new today, and no other`() throws {
        let first = try Activity.pairs(Activity.make())
            .filter { $0.record.firstContact.forActor == .known(true) }
            .map(\.record.id)
        var earliest: [DestinationID: ObservedConnection] = [:]
        for connection in Day.scenario.connections {
            guard let destination = Day.scenario.destination(of: connection.id), destination.isNewToday else {
                continue
            }
            if earliest[destination.id].map({ connection.firstSeen < $0.firstSeen }) ?? true {
                earliest[destination.id] = connection
            }
        }
        #expect(Set(first) == Set(earliest.values.map(\.id)))
        #expect(earliest.count == 2)
        for record in try Activity.records(Activity.make().inputs(through: Day.now))
            where record.firstContact.forActor != .known(true)
        {
            let expected: Observed<Bool> = record.destination == .ofBrowser ? .unknown(.notReported) : .known(false)
            #expect(record.firstContact.forActor == expected)
            #expect(record.firstContact.forMac == expected)
        }
    }

    // MARK: - Session starts

    @Test func `a session start for each agent whose session began in the day, by the moment asked`() throws {
        let activity = try Activity.make()
        let starts = activity.sessionStarts(through: Day.now)
        #expect(starts.map(\.start) == [Day.at(8, 5), Day.at(8, 47), Day.at(9, 12)])
        #expect(starts.map(\.project) == [
            .known(ObservedString("infra-scripts")),
            .known(ObservedString("storefront-web")),
            .known(ObservedString("acme-api")),
        ])
        #expect(activity.sessionStarts(through: Day.at(8, 50)).count == 2)
        #expect(activity.sessionStarts(through: Day.at(8, 4, 59)).isEmpty)
        #expect(activity.sessionStarts(through: Day.scenario.dayStart).isEmpty)

        // OpenClaw's session began 19 days before the sample day, so it has no start in the day.
        let names = try starts.map { start -> String in
            try #require(Day.scenario.actors.first { $0.id == start.subject.id }).name.untrusted
        }
        #expect(names == ["Codex", "Claude Code", "Claude Code"])
    }

    @Test func `a session start names the subject its connections name`() throws {
        let activity = try Activity.make()
        let subjects = Dictionary(
            Activity.records(activity.inputs(through: Day.now)).map { ($0.subject.session, $0.subject) },
            uniquingKeysWith: { first, _ in first }
        )
        for start in activity.sessionStarts(through: Day.now) {
            #expect(subjects[start.subject.session] == start.subject)
        }
    }

    // MARK: - The same every time

    @Test func `the same now gives the same inputs, and a later now moves every time by the same amount`() throws {
        let first = try Activity.make()
        let again = try Activity.make(scenario: DemoScenario(now: Day.now))
        #expect(Activity.records(first.inputs(through: Day.now)) == Activity.records(again.inputs(through: Day.now)))
        #expect(first.sessionStarts(through: Day.now) == again.sessionStarts(through: Day.now))

        let shift: TimeInterval = 86400 * 7 + 1234
        let later = try Activity.make(scenario: DemoScenario(now: Day.now.addingTimeInterval(shift)))
        let moved = Activity.records(later.inputs(through: Day.now.addingTimeInterval(shift)))
        let original = Activity.records(first.inputs(through: Day.now))
        #expect(moved.count == original.count)
        for (moved, original) in zip(moved, original) {
            #expect(moved.firstSeen.timeIntervalSince(original.firstSeen) == shift)
            #expect(moved.subject == original.subject)
            #expect(moved.destination == original.destination)
            #expect(moved.hold == original.hold)
        }
    }

    @Test func `the watermark reads both streams through the moment asked`() throws {
        let watermarks = try Activity.watermarks(Activity.make().inputs(through: Day.at(9, 0)))
        #expect(watermarks == [Watermark(
            connections: .known(Day.at(9, 0)),
            processes: .known(Day.at(9, 0)),
            now: Day.at(9, 0)
        )])
        #expect(DemoActivity.watermark(at: Day.at(9, 0)) == watermarks.first)
    }
}
