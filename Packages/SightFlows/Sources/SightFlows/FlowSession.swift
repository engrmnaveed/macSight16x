// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore

/// A session's project as the store keeps it: its identifier, its path, or both. The path is observed text; the store
/// clears it after 30 days (security-privacy §4), and an identifier alone is then what is left.
public struct FlowProject: Sendable, Hashable {
    /// The project's identifier, or `nil` when none was given.
    public let id: ProjectID?

    /// The project's folder, as observed, or `nil` once it was cleared. Untrusted.
    public let path: ObservedString?

    /// Makes a project, or refuses one with neither an identifier nor a path.
    public init(id: ProjectID?, path: ObservedString?) throws(FlowValueRefusal) {
        try Self.check(id: id, path: path)
        self.id = id
        self.path = path
    }

    private static func check(id: ProjectID?, path: ObservedString?) throws(FlowValueRefusal) {
        guard id != nil || path != nil else { throw .projectIsEmpty }
    }
}

extension FlowProject: RedactedPrinting {
    /// A fixed placeholder. The path is never printed.
    public static let placeholder = "<project>"
}

/// How a session ended: the window from the last sighting of the process whose exit ended it to the moment it was found
/// gone (`AgentSession.End`, which says what differs after a gap in observation).
public struct FlowSessionEnd: Sendable, Hashable {
    /// When that process was last seen running, or, after a gap, the last moment the session is known to have gone on,
    /// if that is earlier.
    public let lastSeen: Date

    /// When it was found gone: the moment the session ended if `isExact`, else some time after.
    public let foundGone: Date

    /// Whether `foundGone` is the moment the session ended.
    public let isExact: Bool

    /// Makes an end, or refuses one found gone before its last sighting, or a time that is not a number.
    public init(lastSeen: Date, foundGone: Date, isExact: Bool) throws(FlowValueRefusal) {
        try FlowTime.check(lastSeen, foundGone)
        try Self.check(lastSeen: lastSeen, foundGone: foundGone)
        self.lastSeen = lastSeen
        self.foundGone = foundGone
        self.isExact = isExact
    }

    private static func check(lastSeen: Date, foundGone: Date) throws(FlowValueRefusal) {
        guard foundGone >= lastSeen else { throw .endBeforeLastSeen }
    }
}

/// One session as the pipeline hands it to the store and as a reader gets it back: the history the session engine does
/// not keep (`../decisions.md` #39 a). Its identity is its root; the store mints its `SessionID`.
///
/// Every fact is the session's latest: the pipeline hands the session again when one changes, and the store takes in
/// what it learned (store.md §15.7). Times are in store time.
public struct FlowSession: Sendable, Hashable {
    /// The session, with the program it was recognized by, which may be not known.
    public let rootProgram: FlowRootProgram

    /// The agent, as an actor. A session's kind, an agent's or a bot's, is its actor's.
    public let actor: FlowActor

    /// The session it was started inside, or `nil` when none is known.
    public let outer: SessionRoot?

    /// Whether nothing lies outside the sessions its chain lists.
    public let isChainComplete: Bool

    /// Its project.
    public let project: FlowSessionFact<FlowProject>

    /// The name of the app or program it was started from. Untrusted.
    public let hostName: FlowSessionFact<ObservedString>

    /// When it was first seen.
    public let firstSeen: Date

    /// Whether `firstSeen` is when it began.
    public let firstSeenIsStart: Bool

    /// How it ended, or `nil` while it goes on.
    public let end: FlowSessionEnd?

    /// Makes a session, or refuses an actor that is not its agent, a session started inside itself, a host's name that
    /// was cut, a pid below zero, or a time that is not a number. An end before the first sighting is not refused:
    /// store time may move back at a start, and the store clamps it.
    public init(
        rootProgram: FlowRootProgram,
        actor: FlowActor,
        outer: SessionRoot?,
        isChainComplete: Bool,
        project: FlowSessionFact<FlowProject>,
        hostName: FlowSessionFact<ObservedString>,
        firstSeen: Date,
        firstSeenIsStart: Bool,
        end: FlowSessionEnd?
    ) throws(FlowValueRefusal) {
        let root = rootProgram.session
        try FlowTime.check(firstSeen)
        try FlowPID.check(root.process, outer?.process)
        try Self.check(root: root, actor: actor, outer: outer)
        try Self.check(hostName: hostName)
        self.rootProgram = rootProgram
        self.actor = actor
        self.outer = outer
        self.isChainComplete = isChainComplete
        self.project = project
        self.hostName = hostName
        self.firstSeen = firstSeen
        self.firstSeenIsStart = firstSeenIsStart
        self.end = end
    }

    /// The session: its root process, its agent and the kind of rule that recognized it.
    public var root: SessionRoot {
        rootProgram.session
    }

    /// Whether the agent is a bot, as the registry said.
    public var kind: SessionKind {
        actor.kind == .bot ? .bot : .agent
    }

    /// Whether it says no more than another row that names it does, such as a connection made in it. So it is where the
    /// session feed never told of it, or where what it told was taken back (`FlowBatch.sessionsNotKept`), and nothing
    /// then says that it still went on after it was first seen. One of which the feed knew no more looks the same.
    var isKnownByNameAlone: Bool {
        outer == nil && !firstSeenIsStart
            && project == .unknown(.notReported) && hostName == .unknown(.notReported)
    }

    /// The same session with another end.
    func ended(_ end: FlowSessionEnd?) throws(FlowValueRefusal) -> FlowSession {
        try FlowSession(
            rootProgram: rootProgram,
            actor: actor,
            outer: outer,
            isChainComplete: isChainComplete,
            project: project,
            hostName: hostName,
            firstSeen: firstSeen,
            firstSeenIsStart: firstSeenIsStart,
            end: end
        )
    }

    /// The same session, no longer said to be started inside another, if that is the one it names. Its chain may then
    /// be incomplete.
    func leaving(_ other: SessionRoot) throws(FlowValueRefusal) -> FlowSession {
        guard outer == other else { return self }
        return try FlowSession(
            rootProgram: rootProgram,
            actor: actor,
            outer: nil,
            isChainComplete: false,
            project: project,
            hostName: hostName,
            firstSeen: firstSeen,
            firstSeenIsStart: firstSeenIsStart,
            end: end
        )
    }

    private static func check(
        root: SessionRoot,
        actor: FlowActor,
        outer: SessionRoot?
    ) throws(FlowValueRefusal) {
        guard actor.key.kind == .registryAgent, root.agent.rawValue.utf8.elementsEqual(actor.key.payload) else {
            throw .sessionDisagrees
        }
        guard outer != root else { throw .sessionInsideItself }
    }

    private static func check(hostName: FlowSessionFact<ObservedString>) throws(FlowValueRefusal) {
        guard hostName.value?.isTruncated != true else { throw .hostNameCut }
    }
}

extension FlowSession: RedactedPrinting {
    /// A fixed placeholder. The project's path and the host's name are never printed.
    public static let placeholder = "<session>"
}

/// What a reader gets for one stored session: the session, with the identifiers the store minted for it, its actor and
/// the session it was started inside.
public struct FlowSessionRecord: Sendable, Hashable {
    /// The session's identifier.
    public let id: SessionID

    /// Its actor's identifier.
    public let actorID: ActorID

    /// The identifier of the session it was started inside, or `nil` when none is known.
    public let outerID: SessionID?

    /// The session.
    public let session: FlowSession

    /// Makes a record, or refuses an outer identifier without an outer session or the reverse.
    public init(
        id: SessionID,
        actorID: ActorID,
        outerID: SessionID?,
        session: FlowSession
    ) throws(FlowValueRefusal) {
        try Self.check(id: id, outerID: outerID, session: session)
        self.id = id
        self.actorID = actorID
        self.outerID = outerID
        self.session = session
    }

    private static func check(
        id: SessionID,
        outerID: SessionID?,
        session: FlowSession
    ) throws(FlowValueRefusal) {
        guard (outerID != nil) == (session.outer != nil) else { throw .sessionDisagrees }
        guard outerID != id else { throw .sessionInsideItself }
    }
}

extension FlowSessionRecord: RedactedPrinting {
    /// A fixed placeholder. Nothing observed is printed.
    public static let placeholder = "<session record>"
}
