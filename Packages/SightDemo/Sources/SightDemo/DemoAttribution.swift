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
struct DemoAttribution: Sendable {
    /// What an input says about one actor, whatever the moment.
    struct Facts: Sendable {
        let actor: DemoActor
        let kind: Subject.Kind
        let name: Subject.Name
        let rule: MatchRule?
        let session: SessionID?
        /// The process the actor started from, which its session's root is.
        let root: ObservedProcess?
    }

    /// Each actor's facts, by its identifier.
    private let facts: [ActorID: Facts]

    /// The actors, in the scenario's order.
    private let order: [ActorID]

    /// Every sample process as it stands at "now", by its key.
    private let processes: [ProcessKey: ObservedProcess]

    /// States who each actor is. An agent the registry lists is named by its entry, with the strongest kind of rule
    /// that entry has; with no registry, or an entry it does not list, by its name as observed.
    ///
    /// `answers` is what the person said the sample day's possible agents are, by actor. It says nothing about any
    /// other actor, and no actor's name.
    init(
        scenario: DemoScenario,
        registry: AgentRegistry?,
        answers: [ActorID: PersonsAnswer] = [:]
    ) throws(DemoActivityRefusal) {
        let rows = SampleDay.actorRows
        guard rows.count == scenario.actors.count,
              zip(rows, scenario.actors).allSatisfy({ $0.name == $1.name.untrusted })
        else {
            throw .incompleteRecord
        }
        let processes = Dictionary(scenario.processes.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        var facts: [ActorID: Facts] = [:]
        for (index, (row, actor)) in zip(rows, scenario.actors).enumerated() {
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
            facts[actor.id] = Facts(
                actor: actor,
                kind: kind,
                name: name,
                rule: rule,
                session: hasSession ? SessionID(rawValue: DemoIdentifier.uuid(.session, index)) : nil,
                root: actor.processes.first.flatMap { processes[$0] }
            )
        }
        self.facts = facts
        order = scenario.actors.map(\.id)
        self.processes = processes
    }

    /// The subject behind `actor`'s connections at `time`.
    func subject(of actor: DemoActor, at time: Date) throws(DemoActivityRefusal) -> Subject {
        guard let facts = facts[actor.id] else { throw .incompleteRecord }
        var running: Observed<Bool>?
        if facts.session != nil {
            running = facts.root.map { .known(Self.isRunning($0, at: time)) } ?? .unknown(.notReported)
        }
        do throws(InputRefusal) {
            return try Subject(
                id: actor.id,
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
        for facts in facts.values where facts.session != nil {
            guard let root = facts.root, root.firstSeen >= start, root.firstSeen <= end else { continue }
            let project: Observed<ObservedString> = facts.actor.project.map { .known($0) } ?? .unknown(.notReported)
            let subject = try subject(of: facts.actor, at: root.firstSeen)
            do throws(InputRefusal) {
                try starts.append(SessionStart(
                    subject: subject,
                    project: project,
                    start: root.firstSeen,
                    isToTheSecond: observer == .everything
                ))
            } catch {
                throw .input(error)
            }
        }
        return Self.inOrder(starts)
    }

    /// The sample day's reads of a thing a person keeps secret (`SampleDay.reads`) from `start` through `end`, in time
    /// order, each by the subject its actor's connections name (so a row reads as that actor's, whatever it is named
    /// by). An actor the tables do not list is a broken table.
    func sensitiveReads(from start: Date, through end: Date) throws(DemoActivityRefusal) -> [SensitiveRead] {
        var reads: [SensitiveRead] = []
        for sample in SampleDay.reads {
            let time = start.addingTimeInterval(TimeInterval(sample.time))
            guard time >= start, time <= end else { continue }
            guard let actor = facts.values.first(where: { $0.actor.name.untrusted == sample.actor })?.actor else {
                throw .incompleteRecord
            }
            try reads.append(SensitiveRead(subject: subject(of: actor, at: time), thing: sample.thing, time: time))
        }
        return reads.sorted { $0.time < $1.time }
    }

    /// Session starts by start time, then by their actor's identifier, so that two starts at one instant keep one
    /// order whatever order they came in.
    static func inOrder(_ starts: [SessionStart]) -> [SessionStart] {
        starts.sorted { first, second in
            if first.start != second.start {
                return first.start < second.start
            }
            return first.subject.id.rawValue.uuidString < second.subject.id.rawValue.uuidString
        }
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

    /// Every actor's facts, in the scenario's order.
    var actors: [Facts] {
        order.compactMap { facts[$0] }
    }

    /// What each actor is, by its identifier.
    var kinds: [ActorID: Subject.Kind] {
        facts.mapValues(\.kind)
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
