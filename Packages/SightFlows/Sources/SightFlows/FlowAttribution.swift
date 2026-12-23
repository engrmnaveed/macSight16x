// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightActorsSessions
import SightCore

/// Who a connection is attributed to, fixed at its first record (apart from one revision of a provisional answer):
/// its process, its actor, its session, how much the answer rests on, how the join was made, and which program made
/// it.
///
/// A session is named by its `SessionRoot`, the session's identity (`../decisions.md` #39 a), on the way into the
/// store; the store mints the session's `SessionID` from it, as it mints an actor's `ActorID` from its key, and a
/// reader gets both back in `FlowRecord`.
public struct FlowAttribution: Sendable, Hashable {
    /// The connection's process, as the store keeps it, or `nil` when the connection's process is not known.
    public let process: FlowProcess?

    /// The actor.
    public let actor: FlowActor

    /// The agent's session, by its root, or `nil` when the answer names none.
    public let session: SessionRoot?

    /// How much the answer rests on.
    public let strength: AttributionStrength

    /// For a session, whether nothing lies outside the sessions its chain lists; `nil` without a session.
    public let chainComplete: Bool?

    /// For a session, whether its root was still running when the connection was joined; `nil` without a session.
    public let rootRunning: FlowFact<Bool>?

    /// How the join was made.
    public let joinFlags: JoinFlags

    /// Which program made the connection.
    public let tool: FlowTool

    /// Makes an attribution, or refuses parts that contradict each other: session facts without a session or a session
    /// without them, an agent without a session or a session of another agent, a strength that does not fit the
    /// actor, flags that contradict each other or the answer, and a tool named by a process whose name is not known.
    public init(
        process: FlowProcess?,
        actor: FlowActor,
        session: SessionRoot?,
        strength: AttributionStrength,
        chainComplete: Bool?,
        rootRunning: FlowFact<Bool>?,
        joinFlags: JoinFlags,
        tool: FlowTool
    ) throws(FlowValueRefusal) {
        self.process = process
        self.actor = actor
        self.session = session
        self.strength = strength
        self.chainComplete = chainComplete
        self.rootRunning = rootRunning
        self.joinFlags = joinFlags
        self.tool = tool
        try check()
    }

    /// The attribution of a resolver's answer for the connection's process. `sessionKind` and `registryName` are what
    /// the registry said of a session's agent; `process` must be the answer's process when given.
    public init(
        _ attribution: Attribution,
        sessionKind: SessionKind?,
        registryName: ObservedString? = nil,
        process: FlowProcess?,
        rootRunning: FlowFact<Bool>?,
        joinFlags: JoinFlags,
        tool: FlowTool
    ) throws(FlowValueRefusal) {
        guard process == nil || process?.key == attribution.process else { throw .processDisagrees }
        let session = attribution.session
        try self.init(
            process: process,
            actor: FlowActor(of: attribution.actor, sessionKind: sessionKind, registryName: registryName),
            session: session,
            strength: attribution.strength,
            chainComplete: session == nil ? nil : attribution.enclosing?.isComplete ?? false,
            rootRunning: rootRunning,
            joinFlags: joinFlags,
            tool: tool
        )
    }

    private func check() throws(FlowValueRefusal) {
        try FlowPID.check(session?.process)
        let hasSession = session != nil
        guard (chainComplete != nil) == hasSession, (rootRunning != nil) == hasSession,
              (actor.key.kind == .registryAgent) == hasSession,
              session.map({ $0.agent.rawValue.utf8.elementsEqual(actor.key.payload) }) ?? true
        else { throw .sessionDisagrees }
        guard (strength == .none) == (actor.key.kind == .notKnown), strength != .remembered || hasSession else {
            throw .strengthDoesNotFitActor
        }
        guard !joinFlags.isSuperset(of: [.provisional, .revised]),
              !joinFlags.contains(.mayHaveLostSession) || !hasSession
        else { throw .joinFlagsDisagree }
        guard tool != .namedByProcess || process?.name.isKnown == true else { throw .toolWithoutName }
    }
}

extension FlowAttribution: RedactedPrinting {
    /// A fixed placeholder. The process's path and name and the actor's are never printed.
    public static let placeholder = "<attribution>"
}
