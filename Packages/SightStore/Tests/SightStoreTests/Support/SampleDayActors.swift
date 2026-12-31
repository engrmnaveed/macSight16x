// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightDemo
@testable import SightFlows

/// Who is behind the sample day's programs, in the words of the session seam. Demo mode states it as data
/// (`SampleDay.actorRows`), since no fingerprint of the copy guide's agents is made up. This states the same to the
/// pipeline, which works out the rest as on any day.
struct SampleDayActors {
    /// The day's browser, by where its app is.
    let browsers: BrowserList

    /// The day's agents and its bot, by the names the store keeps of them.
    let agents: FlowAgents

    /// The sessions of those, whenever they began.
    let sessions: [SampleDaySession]

    private let answers: [ProcessKey: FlowAnswer]

    /// An actor's key and rule are the registry's where the registry lists it. The day's bot is on no registry, so its
    /// key is made up here, and its name is the one the store kept.
    init(_ scenario: DemoScenario, registry: AgentRegistry) {
        var answers: [ProcessKey: FlowAnswer] = [:]
        var agents: [(key: AgentKey, agent: FlowAgent)] = []
        var browsers: [ObservedString] = []
        var sessions: [SampleDaySession] = []
        for (row, actor) in zip(SampleDay.actorRows, scenario.actors) {
            guard let first = actor.processes.first else { continue }
            let entry = registry.entries.first { $0.key.rawValue == row.registryKey }
            let key = entry?.key ?? AgentKey(rawValue: "sample-" + row.name.lowercased())
            let bundle = "/Applications/\(row.name).app"
            var path = "/opt/example/bin/\(row.name)"
            let who: AttributedActor
            switch row.kind {
            case .agent, .bot:
                let rule = entry?.rules.map(\.kind).max() ?? .codeSignature
                who = .session(SessionRoot(process: first, agent: key, rule: rule))
                agents.append((key, FlowAgent(kind: row.kind == .bot ? .bot : .agent, name: actor.name)))
            case .app:
                who = .app(bundlePath: ObservedString(bundle))
                path = "\(bundle)/Contents/MacOS/\(row.name)"
                browsers += row.isBrowser ? [ObservedString(bundle)] : []
            case .possibleAgent:
                who = .program(path: ObservedString(path))
            case .system:
                // The sampling provider reads none of macOS's connections.
                continue
            }
            let own = scenario.processes.filter { actor.processes.contains($0.key) }
            let records = own.map { Self.record($0, at: path, entry: entry) }
            let root = records.first { $0.key == first }
            for record in records {
                answers[record.key] = Self.answer(for: record, of: who, from: root)
            }
            if case let .session(session) = who, let root {
                let program = Self.program(of: root)
                sessions += [
                    SampleDaySession(session, program, project: row.project, midnight: scenario.dayStart),
                ].compactMap(\.self)
            }
        }
        self.answers = answers
        self.sessions = sessions
        self.agents = FlowAgents(agents)
        self.browsers = BrowserList(bundlePaths: browsers, signatures: [])
    }

    /// What the seam says of a process: nothing of one it does not know.
    func answer(of process: ProcessKey) -> FlowAnswer {
        answers[process] ?? .notYet
    }

    /// The answer for a process of an actor's: the one the actor started from, or one that this one ran. It rests on
    /// the process's record and, in a session, on the root's.
    private static func answer(
        for process: ObservedProcess,
        of who: AttributedActor,
        from root: ObservedProcess?
    ) -> FlowAnswer {
        var program: SessionRootProgram?
        var records = [process]
        if case .session = who, let root {
            program = Self.program(of: root)
            records += root.key == process.key ? [] : [root]
        }
        let answer = SessionAttribution.answered(ProcessAnswer(
            attribution: Attribution(
                process: process.key,
                actor: who,
                enclosing: program == nil ? nil : SessionChain.none,
                link: records.count == 1 ? .itself : .ancestor(depth: 1),
                walkEnd: .launchd,
                responsibility: .itself
            ),
            mayHaveLostSession: false,
            rootProgram: program
        ))
        return FlowAnswer(answer, records, answer, of: process.key)
    }

    /// The program a session was recognized by, as its first process ran it.
    private static func program(of root: ObservedProcess) -> SessionRootProgram {
        SessionRootProgram(path: root.executablePath, signing: .known(Made.rootSigning))
    }

    /// A process of the day as the sampling provider has it, which demo mode does not say where it is or who signed it.
    /// All of it was read long ago, so that nothing about an answer is still to come.
    private static func record(_ process: ObservedProcess, at path: String, entry: RegistryEntry?) -> ObservedProcess {
        var record = process
        record.source = .sampling
        record.executablePath = .known(ObservedString(path))
        record.signing = .known(Made.signing("com.example.sample"))
        // The sample states the app by its registry entry. Give the store the evidence for that very entry.
        if let entry, entry.kind == .app {
            for case let .codeSignature(team, identifier) in entry.rules {
                record.signing = .known(Made.signing(identifier.untrusted, team: team.untrusted))
                break
            }
        }
        record.firstSeen = StoreBench.streamTime(process.firstSeen.timeIntervalSince(Made.time(0)))
        record.lastSeen = record.firstSeen
        record.exit = nil
        return record
    }
}
