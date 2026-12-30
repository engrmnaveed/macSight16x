// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightDemo
@testable import SightExplain
import SightNet
import Testing

/// The sample day as the Agents list reads it (B6): its sessions, its possible agent and its totals, against the copy
/// guide's figures, and the same day Activity reads.
struct DemoAgentsTests {
    static func agents(
        registry: AgentRegistry? = Bundled.registry,
        seenBy observer: DemoObserver = .everything
    ) throws -> DemoAgents {
        try DemoAgents(scenario: Day.scenario, activity: Activity.make(registry: registry, observer: observer))
    }

    static func reading(
        at moment: Date = Day.now,
        seenBy observer: DemoObserver = .everything
    ) throws -> AgentsReading {
        try agents(seenBy: observer).reading(at: moment)
    }

    static func name(_ subject: Subject) -> String {
        switch subject.name {
        case let .registered(entry): entry.name.untrusted
        case let .observed(name): name.untrusted
        case .unnamed: ""
        }
    }

    /// The rows of a moment, in the list's order. Asked for `late` seconds after that moment, of a source that has read
    /// nothing since.
    static func rows(
        at moment: Date = Day.now,
        late: TimeInterval = 0,
        seenBy observer: DemoObserver = .everything
    ) throws -> [ListedRun] {
        try day(at: moment, late: late, seenBy: observer).runs
    }

    /// The day of a moment, asked for `late` seconds after it.
    static func day(
        at moment: Date = Day.now,
        late: TimeInterval = 0,
        seenBy observer: DemoObserver = .everything
    ) throws -> ListedDay {
        let day = try ListedDay(reading(at: moment, seenBy: observer), at: moment.addingTimeInterval(late))
        #expect(day.refused == 0)
        return day
    }

    static func names(at moment: Date) throws -> [String] {
        try rows(at: moment).map { name($0.run.subject) }
    }

    // MARK: - The sessions

    /// B6's four, in its order and with its words, but that its second is Cursor: the day has Claude Code's session in
    /// storefront-web there, inside Cursor (the owner's decision of 30 December 2026, M2-41).
    @Test func `at 10:02 the rows are the frame's four, with Claude Code twice`() throws {
        let rows = try Self.rows()
        let context = Activity.context
        #expect(rows.map { Sentence.agentName($0.run, context: context).text }
            == ["Claude Code", "Claude Code", "Codex", "OpenClaw"])
        #expect(rows.map { Sentence.agentState($0.run, now: Day.now, context: context).text } == [
            "Working for 50 min", "Working for 1 h 15 min", "Idle 22 min · active 1 h 35 min today",
            "Always on · 19 days",
        ])
        #expect(rows.prefix(3).map { Sentence.agentProject($0.run, context: context).reading(.styled).text }
            == ["acme-api", "storefront-web", "infra-scripts"])
        #expect(rows.map { Sentence.agentReach($0.run)?.text } == [nil, nil, nil, "Reachable from your network"])
        #expect(Sentence.agentsStatus(rows.map(\.run), context: context)?.text
            == "2 agents are working. 1 is idle, and 1 bot is always on.")
    }

    /// "Inside Cursor", as the registry's entry has the name, for as long as the app runs. Of the others the day does
    /// not say it, and their rows have the project alone.
    @Test func `the session in storefront-web runs inside Cursor, while Cursor runs`() throws {
        func places(_ agents: DemoAgents) -> [String] {
            ListedDay(agents.reading(at: Day.now), at: Day.now).runs.map {
                Sentence.agentPlace($0.run, context: Activity.context).reading(.styled).text
            }
        }
        #expect(try places(Self.agents()) == [
            "acme-api", "storefront-web \u{B7} Inside Cursor", "infra-scripts", "No project",
        ])
        let sessions = try Self.reading().sessions
        #expect(sessions.map(\.hostApp).compactMap(\.self) == [DemoScenarioTests.actor(named: "Cursor")?.id])

        var tables = SampleTables()
        let row = try #require(tables.processes.firstIndex { $0.role == .cursor })
        tables.processes[row].exit = SampleDay.at(10, 1)
        let scenario = DemoScenario(now: Day.now, tables: tables)
        let agents = try DemoAgents(scenario: scenario, activity: Activity.make(scenario: scenario))
        #expect(places(agents)[1] == "storefront-web")
        let after = agents.reading(at: Day.now).sessions.map { ($0.host, $0.hostApp) }
        #expect(after.contains { $0.0 == .none } && after.allSatisfy { $0.1 == nil })
    }

    /// The guide's "Actors today" (§8). OpenClaw's 03:10 connections were seen by the sampling provider, which counts
    /// no bytes, so what it reached and sent is at least the guide's 9 services and 640 KB, and the words say so.
    /// It has run for 19 days, and its figures are today's.
    @Test func `each row's totals are the guide's, and the bot's are at least the guide's`() throws {
        let rows = try Self.rows()
        let totals = rows.map { $0.totals.flatMap { Sentence.serviceTotals($0, context: Activity.context)?.text } }
        #expect(totals == [
            "14 services, 2 new · sent 3.4 MB", "5 services · sent 810 KB", "4 services · sent 210 KB",
            "Today: at least 9 services · sent at least 640 KB",
        ])
        let bot = try #require(rows.last?.totals)
        #expect(bot.services.value == .known(9) && bot.services.coverage == .sampled)
        #expect(bot.sent.value.isKnown && bot.sent.coverage == .sampled)
    }

    @Test func `a session is there from its start, and not before`() throws {
        #expect(try Self.names(at: Day.at(3, 0)) == ["OpenClaw"])
        #expect(try Self.names(at: Day.at(8, 4, 59)) == ["OpenClaw"])
        #expect(try Self.names(at: Day.at(8, 30)) == ["Codex", "OpenClaw"])
        #expect(try Self.names(at: Day.at(8, 46, 59)) == ["Codex", "OpenClaw"])
        #expect(try Self.names(at: Day.at(9, 0)).sorted() == ["Claude Code", "Codex", "OpenClaw"])
        #expect(try Self.names(at: Day.at(9, 12, 30)).count == 4)
    }

    /// Ruling Q17 on M2-12: an ended session is not listed. No session of the sample day ends, so the rule is held on a
    /// process of the day that did.
    @Test func `a session whose first process has exited is not going on`() throws {
        let ended = try #require(Day.scenario.processes.first { $0.exit != nil })
        let exit = try #require(ended.exit?.time)
        #expect(DemoAttribution.isRunning(ended, at: ended.firstSeen))
        #expect(!DemoAttribution.isRunning(ended, at: exit))
        #expect(!DemoAttribution.isRunning(ended, at: ended.firstSeen.addingTimeInterval(-1)))
        for session in try Self.reading().sessions {
            #expect(session.subject.basis.sessionRootRunning == .known(true))
        }
    }

    @Test func `the bot is not said to have been active for any time today, since it began before`() throws {
        let sessions = try Self.reading().sessions
        for session in sessions {
            #expect(session.activeToday.value.isKnown == (session.subject.kind != .bot))
        }
    }

    @Test func `what happened after a moment is no evidence at it`() throws {
        let process = try #require(Day.scenario.processes.first { $0.exit != nil })
        let exit = try #require(process.exit?.time)
        #expect(DemoAgents.moments(of: [process], through: process.firstSeen) == [process.firstSeen])
        #expect(DemoAgents.moments(of: [process], through: exit) == [process.firstSeen, exit])
        #expect(DemoAgents.moments(of: [process], through: process.firstSeen.addingTimeInterval(-1)).isEmpty)
    }

    // MARK: - The possible agent

    @Test func `aider is proposed once it reached its provider and ran its three programs`() throws {
        #expect(try Self.reading(at: Day.at(8, 0)).possibleAgents.isEmpty)
        #expect(try Self.reading(at: Day.at(8, 35)).possibleAgents.isEmpty)
        for moment in [Day.at(8, 40), Day.now] {
            let evidence = try #require(Self.reading(at: moment).possibleAgents.first)
            #expect(Sentence.possibleAgentName(evidence, context: Activity.context).text == "aider")
            #expect(Sentence.possibleAgentCaption(evidence).text == "Talks to a model provider and runs other tools.")
            #expect(evidence.program.kind == .possibleAgent && evidence.program.session == nil)
        }
        #expect(try !Self.names(at: Day.now).contains("aider"))
    }

    /// The evidence names every program the day says aider ran, so none is only counted, and says that its signature is
    /// what it could be known by, so the sheet offers C5's four answers.
    @Test func `every program aider ran is named, and all four answers are offered`() throws {
        let evidence = try #require(Self.reading(at: Day.now).possibleAgents.first)
        #expect(try evidence.tools.count == SampleDayPossibleAgentTests.started().count)
        #expect(evidence.moreTools == 0)
        #expect(PossibleAgentAnswer.offered(for: evidence.knownBy) == PossibleAgentAnswer.allCases)
        #expect(Sentence.classifyLimit(evidence, context: Activity.context) == nil)
    }

    // MARK: - Everything else

    /// The guide's figures, each said with "at least": these rows are of the whole day, and Sight was not running from
    /// 03:25 to 07:41 (the lead's ruling on the feed's review). How many are online is of this moment, and exact.
    @Test func `apps and macOS are at least the guide's figures, and no app is online at 10:02`() throws {
        let today = try ActorsToday(Self.reading(), at: Day.now)
        let context = Activity.context
        let apps = try #require(today.appsSummary)
        // The five apps of the guide's table, and another account's program, whose one place has no name. Cursor, which
        // has the mark, is not among them.
        #expect(Sentence.otherAppsTitle(apps, context: context).text == "Other apps (at least 6)")
        #expect(Sentence.appsTotals(apps, context: context)?.text
            == "0 online now · at least 9 services and at least 1 address · sent at least 5.2 MB")
        #expect(try Sentence.macOSTotals(#require(today.macOS), context: context)?.text
            == "At least 12 services · sent at least 1.4 MB")
        #expect(today.apps.map { Sentence.appName($0, context: context).text }
            == ["Safari", "Slack", "Mail", "Xcode", "Cursor", "Spotify"])
        #expect(today.apps.map { Sentence.appDetail($0, context: context).text } == [
            "At least 8 connections · sent at least 2.0 MB", "At least 2 services · sent at least 1.5 MB",
            "At least 2 services · sent at least 1.0 MB", "At least 3 services · sent at least 500 KB",
            "At least 1 service · sent at least 300 KB", "At least 2 services · sent at least 200 KB",
        ])
    }

    /// Cursor has the mark for both reasons: a known agent runs in it, and it has an agent of its own. It is an app all
    /// the same, and the one of the day with the mark.
    @Test func `the day's one app with an agent inside is Cursor`() throws {
        let today = try Self.day().today
        #expect(today.markedApps.map { Sentence.appName($0, context: Activity.context).text } == ["Cursor"])
        let cursor = try #require(today.markedApps.first)
        #expect(cursor.subject.kind == .app && cursor.subject.session == nil)
        let mark = try #require(today.mark(of: cursor))
        #expect(Sentence.agentsInside(mark, of: cursor, context: Activity.context).text
            == "Claude Code is running in it. Cursor's own agent can't be told apart from the app.")
        // With its session over, or not told, what its entry says is left.
        let alone = try ActorsToday(Self.reading(), at: Day.now)
        #expect(try Sentence.agentsInside(#require(alone.mark(of: cursor)), of: cursor, context: Activity.context).text
            == "Cursor's own agent can't be told apart from the app.")
    }

    /// What of the night can hide a connection: the time Sight was not running, the stretch in which it only looked,
    /// and OpenClaw's connections it saw then, which prove that stretch.
    enum Night: CaseIterable {
        case gap
        case looks
        case sightings

        init?(_ input: BurstGrouper.Input) {
            switch input {
            case .gap: self = .gap
            case .lookedOnly: self = .looks
            case let .connection(record) where record.coverage.existence != .exact: self = .sightings
            case .connection, .watermark: return nil
            }
        }
    }

    /// Without the three the same day reads as the guide has it, exact, and with any one of them it does not.
    @Test func `the night alone is what makes the guide's figures lower bounds`() throws {
        let inputs = try Activity.make().inputs(through: Day.now)
        #expect(Set(inputs.compactMap(Night.init)) == Set(Night.allCases))
        let context = Activity.context
        let day = ActorsToday(toldOf: inputs.filter { Night($0) == nil }, at: Day.now)
        let apps = try #require(day.appsSummary)
        #expect(Sentence.otherAppsTitle(apps, context: context).text == "Other apps (6)")
        #expect(Sentence.appsTotals(apps, context: context)?.text
            == "0 online now · 9 services and 1 address · sent 5.2 MB")
        #expect(try Sentence.macOSTotals(#require(day.macOS), context: context)?.text == "12 services · sent 1.4 MB")
        for night in Night.allCases {
            let some = inputs.filter { Night($0) == nil || Night($0) == night }
            let apps = try #require(ActorsToday(toldOf: some, at: Day.now).appsSummary)
            #expect(Sentence.otherAppsTitle(apps, context: context).text == "Other apps (at least 6)", "\(night)")
        }
    }

    /// The row counts the programs it opens to, and adds up what they have: no two of the day's programs reach one
    /// place, so the places add up too. A browser's row has none.
    @Test func `the Apps row's figures are its rows' own, added up`() throws {
        let today = try ActorsToday(Self.reading(), at: Day.now)
        let apps = try #require(today.appsSummary)
        let rows = today.appsRow
        #expect(rows.map { Self.name($0.subject) } == ["Safari", "Slack", "Mail", "Xcode", "Spotify", "sync-helper"])
        #expect(apps.apps.value == .known(rows.count))
        #expect(apps.onlineNow.value == .known(rows.count(where: \.isOnlineNow)))
        func sum<Value: AdditiveArithmetic>(_ figure: (ServiceTotals) -> Figure<Value>) -> Observed<Value> {
            .known(rows.reduce(.zero) { sum, row in
                guard case let .known(value) = figure(row.totals).value else { return sum }
                return sum + value
            })
        }
        #expect(apps.totals.services.value == sum(\.services) && apps.totals.services.value == .known(9))
        #expect(apps.totals.addresses.value == sum(\.addresses) && apps.totals.addresses.value == .known(1))
        #expect(apps.totals.sent.value == sum(\.sent))
    }

    /// Two rows of the night, OpenClaw's at 03:10, are as the sampling provider sees them, which counts no byte.
    @Test func `the connections are counted from when Sight started again`() throws {
        let gap = try #require(DemoActivity.absence(from: Day.scenario.dayStart))
        for (moment, since) in [
            (gap.from, Observed<Date>.unknown(.notCovered)), (gap.to, .known(gap.to)), (Day.now, .known(gap.to)),
        ] {
            #expect(try Self.reading(at: moment).connectionsCountedSince == since)
        }
        let inputs = try Activity.make().inputs(through: Day.now)
        let blind = Activity.records(inputs).filter { !$0.bytes.isKnown || $0.coverage.bytes != .exact }
        #expect(!blind.isEmpty && blind.allSatisfy { $0.firstSeen < gap.from })
        // The two facts agree: the last account of a stretch in which Sight only looked ends it before then.
        let last = try #require(Activity.looks(inputs).last?.to)
        #expect(last <= gap.to)
    }

    /// `../decisions.md` #62 a.
    @Test func `another account's program is apart from the person's apps`() throws {
        let today = try ActorsToday(Self.reading(), at: Day.now)
        #expect(today.otherAccounts.map { Self.name($0.subject) } == ["sync-helper"])
        #expect(!today.apps.contains { $0.subject.account == .another })
        #expect(today.otherAccounts.map { Sentence.appDetail($0, context: Activity.context).text }
            == ["Another account on this Mac · at least 1 connection · sent at least 12 KB"])
    }
}

// MARK: - One day

extension DemoAgentsTests {
    /// The owner's decision (M2-41): Visual Studio Code is marked as Cursor is, wherever the day has it. The guide's
    /// day has it nowhere, so here it stands in Cursor's place.
    @Test func `a day with Visual Studio Code in the place of Cursor marks it the same`() throws {
        var tables = SampleTables()
        let place = try #require(tables.actors.firstIndex { $0.name == "Cursor" })
        tables.actors[place] = ActorRow(
            name: "Visual Studio Code", kind: .app, activity: .notTracked, processes: [.cursor], registryKey: "vscode"
        )
        let scenario = DemoScenario(now: Day.now, tables: tables)
        let agents = try DemoAgents(scenario: scenario, activity: Activity.make(scenario: scenario))
        let day = ListedDay(agents.reading(at: Day.now), at: Day.now)
        let app = try #require(day.today.markedApps.first)
        #expect(day.today.markedApps.count == 1 && app.subject.kind == .app)
        #expect(try Sentence.agentsInside(#require(day.today.mark(of: app)), of: app, context: Activity.context).text
            == "Claude Code is running in it. Visual Studio Code's own agent can't be told apart from the app.")
        #expect(day.runs.map { Sentence.agentPlace($0.run, context: Activity.context).reading(.styled).text }
            .contains("storefront-web \u{B7} Inside Visual Studio Code"))
        #expect(!day.runs.map { Self.name($0.run.subject) }.contains("Visual Studio Code"))
    }

    @Test func `its connections are Activity's own inputs, and its agents Activity's subjects`() throws {
        let activity = try Activity.make()
        let agents = try DemoAgents(scenario: Day.scenario, activity: activity)
        for moment in [Day.at(0, 0), Day.at(3, 11), Day.at(8, 40), Day.now] {
            let reading = agents.reading(at: moment)
            let inputs = activity.inputs(through: moment)
            let today = ActorsToday(reading, at: moment)
            #expect(today.actors == ActorsToday(toldOf: inputs, at: moment).actors)
            #expect(reading.ledger.gaps == Activity.gaps(inputs))
            #expect(today.watermark == DemoActivity.watermark(at: moment))
            for session in reading.sessions {
                let own = Activity.records(inputs).filter { $0.subject.session == session.subject.session }
                #expect(own.allSatisfy {
                    $0.subject.id == session.subject.id && $0.subject.name == session.subject.name
                })
                #expect(Activity.records(reading.ledger.inputs(of: session.subject)).count == own.count)
            }
        }
        #expect(activity.sessionStarts(through: Day.now).allSatisfy { start in
            agents.reading(at: Day.now).sessions.contains { $0.subject.session == start.subject.session }
        })
    }

    @Test func `with no registry the day still has its rows, named as observed`() throws {
        let reading = try Self.agents(registry: nil).reading(at: Day.now)
        #expect(reading.sessions.count == 4 && reading.possibleAgents.count == 1)
        #expect(reading.sessions.allSatisfy { $0.subject.basis.rule == nil })
    }
}
