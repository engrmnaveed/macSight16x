// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Decides who is behind a process: an agent's session, an app, macOS, or only a program
/// (docs/engineering/actors-and-agents.md §2).
///
/// The answer depends only on the process, the table, the recognizer and the memory. The resolver reads nothing
/// from the system, no clock and no files, and logs nothing. It walks at most `depthLimit` parent links and
/// keeps the chain in fixed storage. Beyond that limit the answer rests on the processes the walk reached
/// having been resolved before, so processes are best resolved as they appear.
public struct LineageResolver<Recognizer: SessionRootRecognizer>: Sendable {
    /// The most parent links one answer may walk, the hop to a responsible process included.
    public static var depthLimit: Int {
        Walk.linkLimit
    }

    /// Recognizes the processes that run an agent.
    public let recognizer: Recognizer

    /// Makes a resolver that recognizes agents with this recognizer.
    public init(recognizer: Recognizer) {
        self.recognizer = recognizer
    }

    /// Who is behind a process. Sessions found on the way are remembered for every process on the walk. A walk
    /// cut short remembers them only below the highest process on it with a remembered session, and nothing if
    /// it met none.
    public func resolve(
        _ key: ProcessKey,
        in table: some ProcessTable,
        memory: inout AttributionMemory
    ) -> Attribution {
        resolveNotingLoss(key, in: table, memory: &memory).answer
    }

    /// Who is behind a process, as `resolve` says, and whether an answer of no session may have lost one: the memory
    /// may have dropped a session the process was in, or a registry file used before may have missed one, and the walks
    /// the answer rests on do not show otherwise (`mayHaveMissedSession(on:in:memory:)`). Never set for an answer that
    /// names a session, whose chain says it instead. The answer has no place for this, so it travels beside it.
    package func resolveNotingLoss(
        _ key: ProcessKey,
        in table: some ProcessTable,
        memory: inout AttributionMemory
    ) -> (answer: Attribution, mayHaveLostSession: Bool) {
        guard let record = table.record(key) else {
            let answer = Self.notInTable(key, memory: &memory)
            // Nothing shows what the process was, nor what lay above it.
            return (answer, answer.session == nil && (memory.evictions > 0 || memory.registryChanges > 0))
        }
        let responsibility = Responsibility(of: record)

        let walk = walk(from: record, linkLimit: Self.depthLimit, in: table, memory: memory)
        memory.noteRead(walk)
        if let found = settle(walk, memory: &memory) {
            let answer = Attribution(
                process: key,
                actor: .session(found.root),
                enclosing: found.chain,
                link: found.link,
                walkEnd: walk.end,
                responsibility: responsibility
            )
            return (answer, false)
        }

        let responsible = responsibleProcess(of: record, after: walk, in: table)
        var mayHaveMissed = memory.evictions > 0
        if let responsible {
            let hop = self.walk(from: responsible.record, linkLimit: responsible.linkLimit, in: table, memory: memory)
            memory.noteRead(hop)
            if var found = settle(hop, memory: &memory) {
                // The answer rests on both walks: this process found no session above it, and the hop found one.
                let reach = Walk.reach(walk.reach, hop.reach)
                // Not remembered for this process: what the system holds responsible is not a parent link.
                let link = found.link == .remembered
                    ? AttributionLink.remembered
                    : .responsibleProcess(responsible.key)
                if memory.mayHaveLostSessions(above: reach) {
                    // Nothing is remembered for this process, so it may have been in a session the memory dropped, or
                    // one a registry file used before missed.
                    found.chain.isComplete = false
                }
                let answer = Attribution(
                    process: key,
                    actor: .session(found.root),
                    enclosing: found.chain,
                    link: link,
                    walkEnd: hop.end,
                    responsibility: responsibility
                )
                return (answer, false)
            }
            mayHaveMissed = mayHaveMissed || mayHaveMissedSession(on: hop, in: table, memory: memory)
        } else {
            mayHaveMissed = mayHaveMissed || Self.couldNotAskResponsible(of: record, memory: memory)
        }

        let answer = fallback(for: record, walk: walk, responsible: responsible, in: table)
        return (answer, mayHaveMissed || mayHaveMissedSession(on: walk, in: table, memory: memory))
    }
}

extension LineageResolver {
    /// The answer for a process the table does not hold: the session remembered for it, else not known.
    static func notInTable(_ key: ProcessKey, memory: inout AttributionMemory) -> Attribution {
        let unread = Responsibility.notReported(.notReported)
        guard let kept = memory.recall(key) else {
            return Attribution(
                process: key,
                actor: .notKnown(.notReported),
                enclosing: nil,
                link: .itself,
                walkEnd: .notInTable,
                responsibility: unread
            )
        }
        return Attribution(
            process: key,
            actor: .session(kept),
            enclosing: memory.chain(of: kept, rememberedFor: key),
            link: .remembered,
            walkEnd: .notInTable,
            responsibility: unread
        )
    }
}

/// One process on a walk, as `decide` sees it: its key, its accepted match, the session remembered for it, and whether
/// the table holds it as exited.
struct Place {
    var key: ProcessKey
    var match: AgentMatch?
    var kept: SessionRoot?
    var hasExited = false
}

/// A session found for a process on the walk, how it reaches that process, and the sessions it was started
/// inside.
struct FoundSession {
    var root: SessionRoot
    var link: AttributionLink
    /// The session's chain as this process's answer gives it: with the process's own doubt.
    var chain: SessionChain
    /// Whether the process itself is in doubt in the session (`AttributionMemory.isInDoubt(_:in:)`), which every
    /// process that joins through it takes too. Never for the session's root.
    var isInDoubt = false
}

extension FoundSession {
    /// The session remembered for a process, with the process's own doubt.
    init(kept: SessionRoot, for process: ProcessKey, link: AttributionLink, memory: AttributionMemory) {
        let isInDoubt = memory.isInDoubt(process, in: kept)
        self.init(
            root: kept,
            link: link,
            chain: memory.chain(of: kept, inDoubt: isInDoubt),
            isInDoubt: isInDoubt
        )
    }
}

/// A responsible process the resolver may follow, and the links left to walk up from it.
struct ResponsibleProcess {
    var key: ProcessKey
    var record: ObservedProcess
    var linkLimit: Int
}

extension LineageResolver {
    /// Follows parent links up from a process until a rule ends the walk, and never past what the walk's
    /// storage holds. It writes nothing to the memory: an answer that rests on it notes that it was read
    /// (`AttributionMemory.noteRead(_:)`).
    func walk(
        from record: ObservedProcess,
        linkLimit: Int,
        in table: some ProcessTable,
        memory: AttributionMemory
    ) -> Walk {
        let linkLimit = min(linkLimit, Walk.linkLimit)
        var walk = Walk(first: record.key)
        var current = record
        while true {
            walk.keys[walk.count] = current.key
            walk.matches[walk.count] = acceptedMatch(for: current)
            walk.exited[walk.count] = current.exit != nil
            walk.count += 1
            walk.earliest = min(walk.earliest, current.key.startMicroseconds)
            walk.latest = max(walk.latest, current.key.startMicroseconds)

            let parent: ProcessKey
            switch Walk.parentLink(of: current, in: table) {
            case let .end(end):
                walk.end = end
                return walk
            case let .parent(key):
                parent = key
            }
            // Every parent named counts, the one the walk stops at included: it lies above the walk's top.
            walk.earliest = min(walk.earliest, parent.startMicroseconds)
            guard walk.links < linkLimit else {
                // Cut short. A session remembered for any process on the walk anchors what lies below it.
                walk.anchor = walk.highestRemembered(in: memory)
                walk.end = walk.anchor == nil ? .depthLimit : .depthLimitAnchored
                return walk
            }
            if let next = table.record(parent) {
                current = next
                continue
            }
            if let kept = memory.session(of: parent) {
                walk.seed = (parent, kept)
                walk.end = .remembered
            } else {
                walk.end = .parentGone
            }
            return walk
        }
    }

    /// Decides each process's session from the top of the walk down and returns the session of the process the
    /// walk started from.
    ///
    /// Each session found is remembered for its process. A walk cut short starts from the highest process on it
    /// with a remembered session, whose entry stands for everything above it, so what it writes rests on that
    /// entry. A walk cut short that met no remembered process writes nothing, so a wrong answer from it cannot
    /// stick.
    func settle(_ walk: Walk, memory: inout AttributionMemory) -> FoundSession? {
        let writes = walk.end != .depthLimit
        let reach = walk.reach
        // A parent gone from the table brings its own doubt, as one still in it does.
        var above = walk.seed
            .map { FoundSession(kept: $0.session, for: $0.process, link: .remembered, memory: memory) }
        var index = walk.anchor ?? walk.count - 1
        while index >= 0 {
            let key = walk.keys[index]
            let kept = memory.recall(key)
            let here = Self.decide(
                Place(key: key, match: walk.matches[index], kept: kept, hasExited: walk.exited[index]),
                above: above,
                walkEnd: walk.end,
                reach: reach,
                memory: memory
            )
            if writes, let here {
                memory.remember(here.root, chain: here.chain, for: key, above: reach, inDoubt: here.isInDoubt)
            }
            above = here
            index -= 1
        }
        return above
    }

    /// One process's session, from its own match, what was remembered for it, and its parent's session.
    ///
    /// A process that runs an agent keeps a remembered session of that agent; if nothing is remembered for it,
    /// joins its parent's session of that agent; or else starts its own. So a process with a session of its own
    /// never joins another by `exec`. A new session carries the session the process was in, else its parent's,
    /// as the one it was started inside, or none if the walk reached `launchd` with neither. Any other process
    /// keeps what was remembered for it, or joins its parent's session. So only a process's own `exec` into
    /// another agent moves it into a new session, and that session still carries the one it left, even when the
    /// process was that session's root. A root that comes back to an agent it ran before is that session again,
    /// with the chain it had. Once the memory may have lost sessions above the walk (`reach`, see
    /// `AttributionMemory.mayHaveLostSessions(above:)`), a chain built afresh lists what is left and says it may be
    /// incomplete; and a process that joins its parent's session with nothing remembered for it may have been in a
    /// session the memory dropped, or one a registry file used before missed, so its chain says so too, for as long as
    /// it stays there; and so does the chain of whatever joins or starts through it.
    ///
    /// A session its owner marked ended takes no new agent process: a process that would join it by running its agent,
    /// or keep it while it runs the agent and is not its root, starts a session of its own, whose chain keeps the
    /// ended session and that session's chain. Its root keeps it, and so does a process remembered in it that the table
    /// holds as exited: whatever it ran in the session, it ran before the end.
    static func decide(
        _ place: Place,
        above: FoundSession?,
        walkEnd: WalkEnd,
        reach: Int64?,
        memory: AttributionMemory
    ) -> FoundSession? {
        let key = place.key
        let kept = place.kept
        let reachedLaunchd = walkEnd == .launchd
        func keeping(_ kept: SessionRoot, _ link: AttributionLink) -> FoundSession {
            FoundSession(kept: kept, for: key, link: link, memory: memory)
        }
        // A process joins its parent's session only when nothing is remembered for it.
        func joining(_ above: FoundSession) -> FoundSession {
            var here = above
            here.link = above.link.oneFurther
            // It may have been in a session the memory dropped, or one a file used before missed, which the parent's
            // session need not lie in; and so may the parent when it joined, also if the walk no longer shows why.
            here.isInDoubt = above.isInDoubt || memory.mayHaveLostSessions(above: reach)
            if here.isInDoubt {
                here.chain.isComplete = false
            }
            return here
        }

        if let match = place.match {
            // The root of an ended session keeps it, and so does a process that has exited; any other process of its
            // agent leaves it for a session of its own.
            if let kept, kept.agent.hasSameBytes(as: match.agent),
               kept.process == key || place.hasExited || !memory.hasEnded(kept)
            {
                return keeping(kept, kept.process == key ? .itself : link(to: kept, under: above))
            }
            // Only a process in no session joins: one in a session would shed the sessions it was in.
            if kept == nil, let above, above.root.agent.hasSameBytes(as: match.agent), !memory.hasEnded(above.root) {
                return joining(above)
            }
            let root = SessionRoot(process: key, agent: match.agent, rule: match.rule)
            let held = memory.chain(of: root)
            var chain: SessionChain = if let held {
                // The same session seen again, for example after its root replaced its program and came back.
                held
            } else if let kept {
                // The session the process was in stays in the chain, even when the process is its root, and so does the
                // doubt the process was in there.
                .startedInside(kept, chain: memory.chain(of: kept, rememberedFor: key), root: root)
            } else if let above {
                .startedInside(above.root, chain: above.chain, root: root)
            } else {
                reachedLaunchd ? .none : .notKnown
            }
            if held == nil,
               memory.mayHaveLostSessions(above: reach) || memory.mayHaveMissedEarlierSessions(of: key)
            {
                // A session the memory dropped, or a file used before missed, may have sat anywhere above, and a root
                // that started before the memory began may have left one it never saw: what is listed is what is left.
                chain.isComplete = false
            }
            return FoundSession(root: root, link: .itself, chain: chain)
        }
        if let kept {
            return keeping(kept, link(to: kept, under: above))
        }
        if let above {
            return joining(above)
        }
        return nil
    }

    /// How a remembered session reaches a process: through its parent if the parent is in the same session,
    /// else only through the memory.
    private static func link(to kept: SessionRoot, under above: FoundSession?) -> AttributionLink {
        if let above, above.root == kept {
            above.link.oneFurther
        } else {
            .remembered
        }
    }

    /// The recognizer's match, if the record has what the claimed rule needs.
    ///
    /// A signature rule needs a signature anchored to Apple, with a team, that is not ad hoc. A path rule needs a
    /// known path. Nothing else can start a session.
    func acceptedMatch(for record: ObservedProcess) -> AgentMatch? {
        guard let match = recognizer.sessionRoot(record) else { return nil }
        switch match.rule {
        case .codeSignature:
            guard case let .known(signing) = record.signing,
                  signing.validity == .anchoredToApple,
                  !signing.isAdHoc,
                  let team = signing.teamIdentifier,
                  !team.untrusted.isEmpty
            else { return nil }
        case .executablePath:
            guard record.executablePath.isKnown else { return nil }
        }
        return match
    }

    /// The process the system holds responsible for this one, if it may be followed: known, started before
    /// it (so never the process itself), in the table, and with a link of the budget left for the hop.
    func responsibleProcess(
        of record: ObservedProcess,
        after walk: Walk,
        in table: some ProcessTable
    ) -> ResponsibleProcess? {
        guard case let .known(key) = record.responsible,
              table.started(key, before: record.key),
              let responsible = table.record(key)
        else { return nil }
        let linkLimit = Self.depthLimit - walk.links - 1
        guard linkLimit >= 0 else { return nil }
        return ResponsibleProcess(key: key, record: responsible, linkLimit: linkLimit)
    }
}
