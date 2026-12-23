// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// The person's answers over the engine's own seeded streams. Those streams change the registry file as they go, and
/// some of the files list the other agent and some do not. Beside the engine that reads those files runs one that gets
/// the same knowledge another way: from the person. Along the stream the two must agree on every session and answer.
/// A failure names the seed that makes it (`SIGHT_FUZZ_SEED`, `SIGHT_FUZZ_COUNT`: see `SessionEnginePropertyTests`).
@Suite("Session engine: what the person said, on random streams")
struct SessionEngineToldPropertyTests {
    /// How the second engine comes to know what the first one's file says of the other agent.
    enum Way: CaseIterable {
        /// From the same file, with nothing said.
        case fromTheFile
        /// No file lists it. Where the first one's does, the person said that it is an agent.
        case saidToBeAnAgent
        /// Every file lists it. Where the first one's does not, the person said that it is just an app.
        case saidToBeAnApp

        /// What the two engines read when the stream has this file.
        func recognizers(for file: AgentMatcher) -> (listed: AgentMatcher, told: ToldRecognizer) {
            let other = ToldFixture.signature(of: .otherAgent)
            let sequence = file.identity.sequence
            let isListed = file.registry.entries.contains { $0.key == EngineRegistry.otherAgent }
            let listed = EngineRegistry.matcher(sequence: sequence, other: isListed, otherKey: otherKey)
            switch self {
            case .fromTheFile:
                return (listed, ToldRecognizer(listed, answers: [:]))
            case .saidToBeAnAgent:
                let without = EngineRegistry.matcher(sequence: sequence, other: false)
                return (listed, ToldRecognizer(without, answers: isListed ? [other: .agent] : [:]))
            case .saidToBeAnApp:
                let with = EngineRegistry.matcher(sequence: sequence, other: true, otherKey: otherKey)
                return (listed, ToldRecognizer(with, answers: isListed ? [:] : [other: .app]))
            }
        }
    }

    /// The other agent's key in the files here. It comes after every other key there, as a told key does: of two
    /// sessions of one process, the one whose key comes first is let go of first when too many have ended.
    static let otherKey = AgentKey(rawValue: "z-other-agent")

    @Test(arguments: Way.allCases)
    func `an answer does to the engine what a registry file that says the same does`(_ way: Way) {
        var differences: [String] = []
        var othersSessions = 0
        var changes = 0
        for history in SessionEnginePropertyTests.histories {
            var pair = Pair(way, limits: history.limits)
            for (index, event) in history.events.enumerated() {
                let changed = pair.apply(event, then: history.ownerSteps(after: index))
                changes += changed
                // Comparing everything after every event takes minutes. What differs in a session or an answer stays
                // different for a while, so it is enough to look now and then, after every change, and at the end.
                guard changed > 0 || index % 50 == 0 || index == history.events.count - 1 else { continue }
                if let difference = pair.difference() {
                    differences.append("seed \(history.seed), event \(index): \(difference)")
                    break
                }
            }
            othersSessions += pair.listed.sessions.keys.count { $0.agent == Self.otherKey }
        }
        #expect(differences.isEmpty, "\(differences.prefix(5))")
        // There is something to agree on.
        guard SessionEnginePropertyTests.histories.count >= SessionEnginePropertyTests.defaultCount else { return }
        #expect(othersSessions >= 300, "\(othersSessions)")
        #expect(changes >= 300, "\(changes)")
    }
}

/// One stream through both engines side by side.
private struct Pair {
    let way: SessionEngineToldPropertyTests.Way
    var listed: Engine
    var told: ToldEngine

    init(_ way: SessionEngineToldPropertyTests.Way, limits: SessionEngineLimits) {
        self.way = way
        let first = way.recognizers(for: EngineRegistry.matcher())
        listed = Engine.fixture(registry: first.listed, limits: limits, opened: false)
        told = ToldEngine.fixture(first.told, limits: limits, opened: false)
    }

    /// Gives both an event and what the owner does after it. Returns how many changes of file were among that.
    mutating func apply(_ event: ProcessEvent, then steps: [SessionStreamHistory.OwnerStep]) -> Int {
        var changes = 0
        listed.apply(event)
        told.apply(event)
        for step in steps {
            switch step {
            case .settle:
                listed.settle()
                told.settle()
            case .subscribeAgain:
                listed.beginOpening(after: SessionStreamHistory.endReason)
                told.beginOpening(after: SessionStreamHistory.endReason)
            case let .change(file):
                let next = way.recognizers(for: file)
                listed.replaceRecognizer(next.listed)
                told.replaceRecognizer(next.told)
                changes += 1
            }
        }
        return changes
    }

    /// What the two do not agree on, if anything.
    func difference() -> String? {
        let one = WhatItCameTo(listed)
        let other = WhatItCameTo(told)
        if one.sessions != other.sessions {
            return "the sessions"
        }
        if one.answers != other.answers {
            return "the answers"
        }
        if one.counts != other.counts {
            return "the counts"
        }
        return one.kinds == expected(other.kinds, beside: one.kinds) ? nil : "the kinds"
    }

    /// The kinds the second engine gave that the first must have given too.
    ///
    /// A file that lists the other agent no more says nothing of it, while one beside which the person said "just an
    /// app" still does. That shows in a session of the agent's first kept after the change, as when a member brings it
    /// back from the memory: the first engine then has no kind for it, and the second has the file's.
    private func expected(
        _ kinds: [SessionRoot: SessionKind],
        beside listed: [SessionRoot: SessionKind]
    ) -> [SessionRoot: SessionKind] {
        guard way == .saidToBeAnApp else { return kinds }
        return kinds.filter { $0.key.agent != SessionEngineToldPropertyTests.otherKey || listed[$0.key] != nil }
    }
}

/// What an engine came to, with the other agent under one key and without which file it read.
private struct WhatItCameTo {
    struct Answer: Hashable {
        var session: SessionRoot?
        var chain: SessionChain?
        var strength: AttributionStrength
        var mayHaveLostSession: Bool
    }

    /// Its sessions, without what is known of their agents.
    var sessions: [SessionRoot: AgentSession] = [:]
    /// The kind of each session's agent, where it is known. Nobody says more than that of a told one.
    var kinds: [SessionRoot: SessionKind] = [:]
    var answers: [ProcessKey: Answer] = [:]
    var counts: [Int] = []

    init(_ engine: SessionEngine<some SessionAgentRecognizer>) {
        for session in engine.sessions.values {
            let same = Self.same(session)
            sessions[same.root] = same
            kinds[same.root] = session.agent?.kind
        }
        answers = engine.tracked.mapValues { tracked in
            Answer(
                session: tracked.answer.session.map(Self.same),
                chain: tracked.answer.enclosing.map(Self.same),
                strength: tracked.answer.strength,
                mayHaveLostSession: tracked.mayHaveLostSession
            )
        }
        counts = [engine.endedSessionsDropped, engine.eventsAfterSettle, engine.memory.registryChanges]
    }

    private static let toldKey = AgentKey(toldFor: ToldFixture.signature(of: .otherAgent))

    /// A root with the other agent under the key the files have for it, whoever told of it.
    private static func same(_ root: SessionRoot) -> SessionRoot {
        guard root.agent == toldKey else { return root }
        return SessionRoot(process: root.process, agent: SessionEngineToldPropertyTests.otherKey, rule: root.rule)
    }

    private static func same(_ chain: SessionChain) -> SessionChain {
        SessionChain(sessions: chain.sessions.map(same), leftOut: chain.leftOut, isComplete: chain.isComplete)
    }

    /// A session without what is known of its agent, and under one file.
    private static func same(_ session: AgentSession) -> AgentSession {
        AgentSession(
            root: same(session.root),
            agent: nil,
            registry: AgentMatcher.empty.identity,
            chain: same(session.chain),
            replaced: session.replaced.map(same),
            rootNowIn: session.rootNowIn.map(same),
            strength: session.strength,
            firstSeen: session.firstSeen,
            firstSeenIsStart: session.firstSeenIsStart,
            host: session.host,
            project: session.project,
            projectID: session.projectID,
            life: session.life,
            end: session.end,
            activity: session.activity,
            counts: session.counts,
            gaps: session.gaps
        )
    }
}
