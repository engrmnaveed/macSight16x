// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
import SightExplain
import SightNet

/// The copy guide's sample day as the Agents list reads it (B6), at any moment of the day (M2-12).
///
/// It is the same day Activity reads: its connections are `DemoActivity`'s own inputs, and its agents are the same
/// subjects, with the same identifiers, sessions and names, so the two can never disagree. Demo mode runs neither the
/// session engine nor the rule for possible agents, so what those would say is stated from the sample tables:
///
/// - **The sessions** are the agents' and the bot's, each from its first process, two of one agent apart
///   (`SampleTables`). One is given only while that process runs: an ended session has no row. Its activity is the
///   starts and exits of its processes, which is what the session engine notes; its connections are added by whoever
///   reads it (`OngoingSession.run(today:at:countedSince:)`).
/// - **Since when its connections are counted** is 07:41, when Sight started again: every one since is. Of the night
///   before it, some are as the sampling provider sees them (`TrafficRow.isSampled`), which counts no byte.
/// - **How long an agent was active today** is from the start of its session to its latest activity, for a session that
///   began in the day: the guide's 1 h 35 min for Codex, from 08:05 to 09:40. The bot's, which began before, is not
///   known, and nothing says it.
/// - **What each runs inside** is the app the actors' table gives (`ActorRow.inside`), for as long as its process runs:
///   Cursor for Claude Code's session in storefront-web. Of the others the day does not say it.
/// - **What each can be reached from** is the session's own among the day's listeners (`SampleTables.listeners`).
/// - **The possible agent** is aider, once it had reached its model provider and started every program the day says it
///   ran. It is called an agent only when the person said that it is one: a day made with their answer has it among the
///   sessions or the apps, and as a possible agent no more. That it could be known by its signature, so that all four
///   of C5's answers are offered, is stated here and not read from the day, which does not say who signed it.
///
/// It reads nothing of the Mac and no clock: the caller passes the moment.
public struct DemoAgents: Sendable {
    /// One agent's or bot's session, whatever the moment.
    private struct Session {
        let subject: Subject
        let project: AgentRun.Project
        /// The app it runs inside, where the day says one.
        let app: DemoAttribution.Facts?
        let root: ObservedProcess
        let processes: [ObservedProcess]
        let exposure: AgentRun.Reach
    }

    /// One program that may be an agent, whatever the moment.
    private struct Program {
        let subject: Subject
        let root: ObservedProcess
        /// The programs it started.
        let tools: [ObservedProcess]
    }

    private let activity: DemoActivity
    private let dayStart: Date
    private let sessions: [Session]
    private let programs: [Program]

    /// Makes the sample day's agents over its activity, or refuses sample tables that are broken.
    public init(scenario: DemoScenario, activity: DemoActivity) throws(DemoActivityRefusal) {
        self.activity = activity
        dayStart = scenario.dayStart
        let attribution = activity.attribution
        let listeners = try attribution.listenersBySession()
        var sessions: [Session] = []
        var programs: [Program] = []
        for facts in attribution.actors {
            let processes = attribution.processes(of: facts.actor)
            switch facts.kind {
            case .agent, .bot:
                // A session is given only while its root runs, so its subject is the one named while it does.
                let subject = try attribution.subject(of: facts.actor, at: facts.root.firstSeen)
                try sessions.append(Session(
                    subject: subject,
                    project: facts.actor.project.map { .named($0, parent: nil) } ?? .none,
                    app: attribution.app(around: facts),
                    root: facts.root,
                    processes: processes,
                    exposure: Self.exposure(of: subject, by: listeners[facts.part] ?? [])
                ))
            case .possibleAgent:
                try programs.append(Program(
                    subject: attribution.subject(of: facts.actor, at: facts.root.firstSeen),
                    root: facts.root,
                    tools: Array(processes.dropFirst())
                ))
            case .app, .system, .program, .notKnown:
                continue
            }
        }
        self.sessions = sessions
        self.programs = programs
        // What `reading(at:)` leaves out at any moment is only what has not happened by then: the day's own evidence is
        // held to be right here.
        let inputs = activity.inputs(through: scenario.now)
        for program in programs {
            _ = try Self.evidence(of: program, among: inputs, at: scenario.now)
        }
    }

    /// Everything the Agents list reads at `moment`: what had happened by then, with a watermark that has read both of
    /// demo mode's streams through it.
    public func reading(at moment: Date) -> AgentsReading {
        let inputs = activity.inputs(through: moment)
        var ledger = ActorsLedger(dayStart: dayStart)
        // The day keeps every place an agent or a bot reached: none of them is a browser.
        ledger.apply(inputs, treatedAsBrowsers: [])
        let today = ActorsToday(ledger, connections: connections, at: moment)
        return AgentsReading(
            ledger: ledger,
            connectionsCountedSince: countedSince(at: moment),
            connections: connections,
            closed: nil,
            // The day knows of every one, all along.
            sessions: SessionsGoingOn(all: sessions.compactMap { ongoing($0, today: today, at: moment) }, at: moment),
            possibleAgents: programs.compactMap { program in
                (try? Self.evidence(of: program, among: inputs, at: moment)).flatMap(\.self)
            },
            // The day has one, OpenClaw, so its list never says that none is recognized.
            recognizesBots: true
        )
    }

    /// Everything the page of one session going on reads at `moment`, or `nil` for a session that is not going on then.
    ///
    /// Its commands are the programs it started: Claude Code's are the 212 the copy guide counts, and the day says of
    /// no other session that it ran any. The day keeps every place an agent or a bot reached, so why none is kept is
    /// never asked.
    ///
    /// What the day can know is its observer's to say (`DemoObserver`). The sampler alone looks for programs too, so a
    /// command can have come and gone between two looks, and it sees no file.
    public func sessionReading(of id: SessionID, at moment: Date) -> AgentSessionReading? {
        let inputs = activity.inputs(through: moment)
        let today = ActorsToday(inputs, dayStart: dayStart, connections: connections, at: moment)
        guard let session = sessions.first(where: { $0.subject.session == id }),
              let ongoing = ongoing(session, today: today, at: moment)
        else { return nil }
        let commands = session.processes.dropFirst().map(\.firstSeen).filter { $0 <= moment }
        let reads = activity.sensitiveReads(through: moment).filter { $0.subject.session == id }
        return AgentSessionReading(
            inputs: inputs,
            dayStart: dayStart,
            hasUnreadable: false,
            connectionsCountedSince: countedSince(at: moment),
            connections: connections,
            closed: nil,
            session: ongoing,
            commands: .began(commands, coverage: activity.observer.capabilities.coverage.existence),
            files: activity.observer == .everything ? .read(reads, coverage: .exact) : .notWatched,
            unkeptPlaces: .noReasonNow
        )
    }

    /// What the day's observer can know of its connections, at any moment of the day.
    private var connections: AgentSessionReading.Connections {
        let seen = activity.observer.capabilities
        return .seen(seen.coverage, areDecided: seen.canEnforce)
    }

    /// When the day's connections began to be counted, as it is known at `moment`: at the end of the time Sight was not
    /// running, and not at all before, nor by an observer that only looks at them.
    private func countedSince(at moment: Date) -> Observed<Date> {
        guard activity.observer.countsData, let start = DemoActivity.absence(from: dayStart)?.to, moment >= start else {
            return .unknown(.notCovered)
        }
        return .known(start)
    }

    /// A session as it stands at `moment`, or `nil` before it began and once it ended.
    private func ongoing(_ session: Session, today: ActorsToday, at moment: Date) -> OngoingSession? {
        guard DemoAttribution.isRunning(session.root, at: moment) else { return nil }
        let noted = Self.moments(of: session.processes, through: moment)
        var activity = SessionActivity(covering: [.process])
        for time in noted {
            activity.note(ActivityEvidence(kind: .process, moment: time))
        }
        let start = session.root.firstSeen
        let latest = (noted + [today.actor(session.subject)?.latestActivity].compactMap(\.self)).max()
        let activeToday: Figure<Duration> = if start >= dayStart, let latest, latest >= start {
            Figure(exactly: .seconds(latest.timeIntervalSince(start)))
        } else {
            Figure(notKnown: .notReported)
        }
        // The app the day says it runs inside, by its name in its own row, while its process runs.
        let app = session.app.flatMap { DemoAttribution.isRunning($0.root, at: moment) ? $0 : nil }
        return OngoingSession(
            subject: session.subject,
            project: session.project,
            host: app.map { .app(named: $0.name) } ?? (session.app == nil ? .notKnown : .none),
            hostApp: app?.actor.id,
            start: .began(start),
            activity: activity,
            activeToday: activeToday,
            exposure: .known(session.exposure)
        )
    }

    /// The starts and the exits of processes that had happened by `moment`.
    static func moments(of processes: [ObservedProcess], through moment: Date) -> [Date] {
        processes.flatMap { [$0.firstSeen, $0.exit?.time].compactMap(\.self) }.filter { $0 <= moment }
    }

    /// What was seen of a possible agent by `moment`, or `nil` until it had reached a model provider and started every
    /// program the day says it ran.
    private static func evidence(
        of program: Program,
        among inputs: [BurstGrouper.Input],
        at moment: Date
    ) throws(DemoActivityRefusal) -> PossibleAgentEvidence? {
        guard let provider = modelProvider(reachedBy: program.subject, among: inputs),
              program.tools.allSatisfy({ $0.firstSeen <= moment })
        else { return nil }
        var names: [ObservedString] = []
        for tool in program.tools {
            guard case let .known(name) = tool.name else { throw .incompleteRecord }
            names.append(name)
        }
        do throws(AgentsInputRefusal) {
            return try PossibleAgentEvidence(
                program: program.subject,
                running: .known(DemoAttribution.isRunning(program.root, at: moment)),
                provider: provider,
                tools: names,
                // Every program the day says it ran is named above, each by a name of its own.
                moreTools: 0,
                // Stated for the demo: the day's streams say nothing of who signed a program.
                knownBy: .signature
            )
        } catch {
            throw .agents(error)
        }
    }

    /// The model provider a program reached last, by the knowledge base's category, or `nil` for none.
    private static func modelProvider(
        reachedBy subject: Subject,
        among inputs: [BurstGrouper.Input]
    ) -> Destination? {
        for case let .connection(record) in inputs.reversed() where record.subject.id == subject.id {
            if record.destination.category?.rawValue == DestinationCategory.modelProviders.rawValue {
                return record.destination
            }
        }
        return nil
    }

    /// How far the widest of a session's listeners can be reached from.
    private static func exposure(of subject: Subject, by listeners: [SampleListener]) -> AgentRun.Reach {
        AgentRun.Reach(widestOf: listeners.map {
            Exposure(subject: subject, reach: .known($0.reach), port: .known($0.port))
        })
    }
}
