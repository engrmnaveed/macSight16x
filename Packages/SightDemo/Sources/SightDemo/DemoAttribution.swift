// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
import SightExplain
import SightNet

/// Who is behind each sample process, as the timeline's inputs (`DemoActivity`) and the Agents list's (`DemoAgents`)
/// name them: stated as data, from the scenario's actors and the sample tables, never worked out from anything
/// observed.
///
/// **An actor is found by the process it started from**, as the session engine knows a session by its root, and never
/// by its name or its identifier: two sessions of one agent share both.
struct DemoAttribution: Sendable {
    /// What an input says about one actor in one session, whatever the moment.
    struct Facts: Sendable {
        let actor: DemoActor
        let kind: Subject.Kind
        let name: Subject.Name
        let rule: MatchRule?
        let session: SessionID?
        /// The process the actor started from, which its session's root is.
        let root: ObservedProcess
        /// The part that process plays, by which the sample tables name the session.
        let part: SampleProcess
        /// The key of the registry's entry for the actor, where the tables give one.
        let registryKey: String?
        /// The app that the session runs inside, by the part the app's first process plays, where the tables say one.
        let inside: SampleProcess?
    }

    /// Every actor's facts, once for each of its sessions, in the scenario's order.
    let actors: [Facts]

    /// Where each is among `actors`, by the process it started from.
    private let places: [ProcessKey: Int]

    /// Every sample process as it stands at "now", by its key.
    private let processes: [ProcessKey: ObservedProcess]

    /// The day's reads of a thing a person keeps secret, as the tables have them.
    private let samples: [SampleRead]

    /// The day's programs that accept connections, as the tables have them.
    private let listeners: [SampleListener]

    /// States who each actor is. An agent or an app the registry lists is named by its entry, with the strongest kind
    /// of rule that entry has; with no registry, or an entry it does not list, by its name as observed.
    ///
    /// `answers` is what the person said the sample day's possible agents are, by actor. It says nothing about any
    /// other actor, and no actor's name.
    init(
        scenario: DemoScenario,
        registry: AgentRegistry?,
        answers: [ActorID: PersonsAnswer] = [:]
    ) throws(DemoActivityRefusal) {
        let rows = scenario.tables.actors
        guard rows.count == scenario.actors.count,
              zip(rows, scenario.actors).allSatisfy({ $0.name == $1.name.untrusted })
        else {
            throw .incompleteRecord
        }
        let processes = Dictionary(scenario.processes.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        var actors: [Facts] = []
        var places: [ProcessKey: Int] = [:]
        for (index, (row, actor)) in zip(rows, scenario.actors).enumerated() {
            guard let part = row.processes.first, let root = actor.processes.first.flatMap({ processes[$0] }),
                  places.updateValue(index, forKey: root.key) == nil
            else {
                throw .incompleteRecord
            }
            let entry = row.registryKey.flatMap { key in registry?.entries.first { $0.key.rawValue == key } }
            let kind = Self.kind(actor.kind, said: answers[actor.id])
            var name = Subject.Name.observed(actor.name)
            var rule: MatchRule?
            if let entry, let strongest = entry.rules.map(\.kind).max() {
                name = .registered(entry)
                rule = strongest
            } else if kind == .system {
                name = .unnamed
            }
            let hasSession = kind == .agent || kind == .bot
            actors.append(Facts(
                actor: actor,
                kind: kind,
                name: name,
                rule: rule,
                session: hasSession ? SessionID(rawValue: DemoIdentifier.uuid(.session, index)) : nil,
                root: root,
                part: part,
                registryKey: row.registryKey,
                inside: row.inside
            ))
        }
        self.actors = actors
        self.places = places
        self.processes = processes
        samples = scenario.tables.reads
        listeners = scenario.tables.listeners
    }

    /// The facts of the actor that started from the process that plays `part`, or `nil` where none did.
    func facts(startedAs part: SampleProcess) -> Facts? {
        actors.first { $0.part == part }
    }

    /// The app of the day that the session of these facts runs inside, or `nil` where the day does not say. One that is
    /// no app of the day's is a broken table.
    func app(around facts: Facts) throws(DemoActivityRefusal) -> Facts? {
        guard let part = facts.inside else { return nil }
        guard let app = self.facts(startedAs: part), app.kind == .app else { throw .incompleteRecord }
        return app
    }

    /// The day's listeners (`SampleTables.listeners`) by the session that each listens in; one of an app, or of a
    /// program that is no actor of the day, is in none. As for a read, a session the tables do not list, or one of
    /// another actor than the listener's name says, is a broken table; and so is an agent's or a bot's listener with no
    /// session, whose reach nothing would then say.
    func listenersBySession() throws(DemoActivityRefusal) -> [SampleProcess: [SampleListener]] {
        var bySession: [SampleProcess: [SampleListener]] = [:]
        for listener in listeners {
            if let part = listener.session {
                guard let facts = facts(startedAs: part), facts.session != nil,
                      facts.actor.name.untrusted == listener.name
                else {
                    throw .incompleteRecord
                }
                bySession[part, default: []].append(listener)
            } else if actors.contains(where: { $0.session != nil && $0.actor.name.untrusted == listener.name }) {
                throw .incompleteRecord
            }
        }
        return bySession
    }

    /// The subject behind `actor`'s connections at `time`, in the session `actor` is of.
    func subject(of actor: DemoActor, at time: Date) throws(DemoActivityRefusal) -> Subject {
        guard let place = actor.processes.first.flatMap({ places[$0] }) else { throw .incompleteRecord }
        return try subject(of: actors[place], at: time)
    }

    /// The subject these facts are of, at `time`.
    private func subject(of facts: Facts, at time: Date) throws(DemoActivityRefusal) -> Subject {
        let running: Observed<Bool>? = facts.session == nil ? nil : .known(Self.isRunning(facts.root, at: time))
        do throws(InputRefusal) {
            return try Subject(
                id: facts.actor.id,
                session: facts.session,
                kind: facts.kind,
                name: facts.name,
                basis: Subject.Basis(strength: .observed, rule: facts.rule, sessionRootRunning: running)
            )
        } catch {
            throw .input(error)
        }
    }

    /// The program that made a connection of `actor`'s from the process `key`: the actor itself from its first process,
    /// otherwise a tool it ran, named by its process.
    func tool(_ key: ProcessKey, of actor: DemoActor) -> ConnectionActivity.Tool {
        guard key != actor.processes.first else { return .subjectItself }
        switch processes[key]?.name {
        case let .known(name): return .named(name)
        case let .unknown(reason): return .notKnown(reason)
        case nil: return .notKnown(.notReported)
        }
    }

    /// The session starts whose root started from `start` through `end`, in time order (`inOrder`): an agent's or a
    /// bot's that began before the day has none in it. The sampler sees none of them start.
    func sessionStarts(
        from start: Date,
        through end: Date,
        by observer: DemoObserver
    ) throws(DemoActivityRefusal) -> [SessionStart] {
        var starts: [SessionStart] = []
        for facts in actors where facts.session != nil {
            let began = facts.root.firstSeen
            guard began >= start, began <= end else { continue }
            let project: Observed<ObservedString> = facts.actor.project.map { .known($0) } ?? .unknown(.notReported)
            let subject = try subject(of: facts, at: began)
            do throws(InputRefusal) {
                try starts.append(SessionStart(
                    subject: subject,
                    project: project,
                    start: began,
                    isToTheSecond: observer == .everything
                ))
            } catch {
                throw .input(error)
            }
        }
        return Self.inOrder(starts)
    }

    /// The day's reads of a thing a person keeps secret (`SampleTables.reads`) from `start` through `end`, in time
    /// order, each by the subject its session's connections name (so a row reads as that actor's, whatever it is named
    /// by). A session the tables do not list, or one of another actor than the read says, is a broken table.
    func sensitiveReads(from start: Date, through end: Date) throws(DemoActivityRefusal) -> [SensitiveRead] {
        var reads: [SensitiveRead] = []
        for sample in samples {
            let time = start.addingTimeInterval(TimeInterval(sample.time))
            guard time >= start, time <= end else { continue }
            guard let facts = facts(startedAs: sample.session), facts.actor.name.untrusted == sample.actor else {
                throw .incompleteRecord
            }
            try reads.append(SensitiveRead(subject: subject(of: facts, at: time), thing: sample.thing, time: time))
        }
        return reads.sorted { $0.time < $1.time }
    }

    /// Session starts by start time, then by their actor's identifier and their own, so that two starts at one instant
    /// keep one order whatever order they came in.
    static func inOrder(_ starts: [SessionStart]) -> [SessionStart] {
        starts.sorted { first, second in
            if first.start != second.start {
                return first.start < second.start
            }
            return order(first.subject).lexicographicallyPrecedes(order(second.subject))
        }
    }

    /// What orders two subjects: the actor's identifier, then the session's.
    private static func order(_ subject: Subject) -> [String] {
        [subject.id.rawValue.uuidString, subject.session?.rawValue.uuidString ?? ""]
    }

    /// The kind of subject a sample actor is: what the tables say, and of a possible agent what the person said, if
    /// they said anything.
    private static func kind(_ kind: DemoActor.Kind, said answer: PersonsAnswer?) -> Subject.Kind {
        switch (kind, answer) {
        case (.agent, _): .agent
        case (.bot, _): .bot
        case (.app, _): .app
        case (.system, _): .system
        case (.possibleAgent, nil): .possibleAgent
        case (.possibleAgent, .agent): .agent
        case (.possibleAgent, .bot): .bot
        case (.possibleAgent, .app): .app
        }
    }

    /// What each actor is, by its identifier: the same in each of its sessions.
    var kinds: [ActorID: Subject.Kind] {
        Dictionary(actors.map { ($0.actor.id, $0.kind) }, uniquingKeysWith: { first, _ in first })
    }

    /// The processes of `actor`, the one it started from first, each as it stands at "now".
    func processes(of actor: DemoActor) -> [ObservedProcess] {
        actor.processes.compactMap { processes[$0] }
    }

    /// Whether a process had started and not exited at `time`.
    static func isRunning(_ process: ObservedProcess, at time: Date) -> Bool {
        process.firstSeen <= time && (process.exit.map { $0.time > time } ?? true)
    }
}
