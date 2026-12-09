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

    /// Who is behind a process. Sessions found on the way are remembered for every process on the walk.
    public func resolve(
        _ key: ProcessKey,
        in table: some ProcessTable,
        memory: inout AttributionMemory
    ) -> Attribution {
        guard let record = table.record(key) else {
            let unread = Responsibility.notReported(.notReported)
            if let kept = memory.recall(key) {
                return Attribution(
                    process: key,
                    actor: .session(kept),
                    link: .remembered,
                    walkEnd: .notInTable,
                    responsibility: unread
                )
            }
            return Attribution(
                process: key,
                actor: .notKnown(.notReported),
                link: .itself,
                walkEnd: .notInTable,
                responsibility: unread
            )
        }
        let responsibility = Responsibility(of: record)

        let walk = walk(from: record, linkLimit: Self.depthLimit, in: table, memory: &memory)
        if let found = settle(walk, memory: &memory) {
            return Attribution(
                process: key,
                actor: .session(found.root),
                link: found.link,
                walkEnd: walk.end,
                responsibility: responsibility
            )
        }

        let responsible = responsibleProcess(of: record, after: walk, in: table)
        if let responsible {
            let hop = self.walk(from: responsible.record, linkLimit: responsible.linkLimit, in: table, memory: &memory)
            if let found = settle(hop, memory: &memory) {
                // Not remembered for this process: what the system holds responsible is not a parent link.
                let link = found.link == .remembered
                    ? AttributionLink.remembered
                    : .responsibleProcess(responsible.key)
                return Attribution(
                    process: key,
                    actor: .session(found.root),
                    link: link,
                    walkEnd: walk.end,
                    responsibility: responsibility
                )
            }
        }

        return fallback(for: record, walk: walk, responsible: responsible, in: table)
    }
}

/// A session found for a process on the walk, and how it reaches that process.
struct FoundSession {
    var root: SessionRoot
    var link: AttributionLink
}

/// The processes a walk passed through, nearest first, held in fixed storage so the walk does not allocate.
struct Walk {
    /// Fixed storage for one entry per process on a walk. Its size sets `linkLimit`.
    typealias Storage<Element> = InlineArray<33, Element>

    /// The most parent links a walk follows: one fewer than the processes its storage holds.
    static let linkLimit = Storage<ProcessKey>.count - 1

    /// The processes on the walk, the one it started from first.
    var keys: Storage<ProcessKey>

    /// The accepted agent match for each process on the walk.
    var matches: Storage<AgentMatch?>

    /// How many processes the walk passed through.
    var count = 0

    /// Why it stopped.
    var end = WalkEnd.launchd

    /// The session remembered for a parent that is no longer in the table, when the walk ended there.
    var seed: SessionRoot?

    /// How many parent links it followed.
    var links: Int {
        count - 1
    }

    init(first key: ProcessKey) {
        keys = InlineArray(repeating: key)
        matches = InlineArray(repeating: nil)
    }
}

extension LineageResolver {
    /// Follows parent links up from a process until a rule ends the walk, and never past what the walk's
    /// storage holds.
    func walk(
        from record: ObservedProcess,
        linkLimit: Int,
        in table: some ProcessTable,
        memory: inout AttributionMemory
    ) -> Walk {
        let linkLimit = min(linkLimit, Walk.linkLimit)
        var walk = Walk(first: record.key)
        var current = record
        while true {
            walk.keys[walk.count] = current.key
            walk.matches[walk.count] = acceptedMatch(for: current)
            walk.count += 1

            guard case let .known(parent) = current.parent else {
                walk.end = .parentUnknown(current.parent.unknownReason ?? .notReported)
                return walk
            }
            // launchd is known by its pid, never by a name. Only launchd itself has pid 0 above it; any other
            // parent below 2 is not one the walk can follow.
            guard parent.pid > 1 else {
                let reachedLaunchd = parent.pid == 1 || (parent.pid == 0 && current.key.pid == 1)
                walk.end = reachedLaunchd ? .launchd : .parentUnknown(.notReported)
                return walk
            }
            guard table.started(parent, before: current.key) else {
                walk.end = .parentNotOlder
                return walk
            }
            guard walk.links < linkLimit else {
                walk.end = .depthLimit
                return walk
            }
            if let next = table.record(parent) {
                current = next
                continue
            }
            if let kept = memory.recall(parent) {
                walk.seed = kept
                walk.end = .remembered
            } else {
                walk.end = .parentGone
            }
            return walk
        }
    }

    /// Decides each process's session from the top of the walk down, remembering each one, and returns the
    /// session of the process the walk started from.
    ///
    /// A walk cut short at the limit uses the memory as any walk does: the topmost process it reached takes
    /// the session remembered for it, and those below take theirs or their parent's.
    func settle(_ walk: Walk, memory: inout AttributionMemory) -> FoundSession? {
        var above = walk.seed.map { FoundSession(root: $0, link: .remembered) }
        var index = walk.count - 1
        while index >= 0 {
            let key = walk.keys[index]
            let kept = memory.recall(key)
            let here = Self.decide(key: key, match: walk.matches[index], kept: kept, above: above)
            if let here {
                memory.remember(here.root, for: key)
            }
            above = here
            index -= 1
        }
        return above
    }

    /// One process's session, from its own match, what was remembered for it, and its parent's session.
    ///
    /// A process that runs an agent keeps a remembered session of that agent, joins its parent's session of
    /// that agent, or else starts its own, carrying the session it was in or its parent's as the session it
    /// was started inside. Any other process keeps what was remembered for it, or joins its parent's session.
    /// So only a process's own `exec` into another agent moves it into a new session, and that session still
    /// carries the one it left.
    static func decide(
        key: ProcessKey,
        match: AgentMatch?,
        kept: SessionRoot?,
        above: FoundSession?
    ) -> FoundSession? {
        if let match {
            if let kept, kept.agent == match.agent {
                return FoundSession(root: kept, link: kept.process == key ? .itself : link(to: kept, under: above))
            }
            if let above, above.root.agent == match.agent {
                return FoundSession(root: above.root, link: above.link.oneFurther)
            }
            let root = SessionRoot.started(by: key, agent: match.agent, rule: match.rule, inside: kept ?? above?.root)
            return FoundSession(root: root, link: .itself)
        }
        if let kept {
            return FoundSession(root: kept, link: link(to: kept, under: above))
        }
        if let above {
            return FoundSession(root: above.root, link: above.link.oneFurther)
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
    /// A signature rule needs a valid signature with a team that is not ad hoc. A path rule needs a known
    /// path. Nothing else can start a session.
    func acceptedMatch(for record: ObservedProcess) -> AgentMatch? {
        guard let match = recognizer.sessionRoot(record) else { return nil }
        switch match.rule {
        case .codeSignature:
            guard case let .known(signing) = record.signing,
                  signing.isValid,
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

/// A responsible process the resolver may follow, and the links left to walk up from it.
struct ResponsibleProcess {
    var key: ProcessKey
    var record: ObservedProcess
    var linkLimit: Int
}
