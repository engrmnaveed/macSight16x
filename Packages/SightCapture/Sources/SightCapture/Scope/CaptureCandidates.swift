// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// Who a recording may name at this moment, as the caller knows them: the registry's actors and the sessions now
/// running. A scope is made against these, never from the names in a filter alone (filter-language.md §12).
public struct CaptureCandidates: Sendable {
    /// What an actor is, by the words Sight has for them.
    public enum Kind: Sendable, Hashable, CaseIterable {
        /// An agent.
        case agent
        /// A bot.
        case bot
        /// An app, or any other program that is no agent's, no bot's and not known to be a browser.
        case app
        /// A browser.
        case browser
    }

    /// An entry of the registry.
    public struct Actor: Sendable, Hashable {
        /// The entry's identifier.
        public let id: CaptureActorID

        /// The entry's name, to say what a person who wrote it may mean. It never chooses what is recorded.
        public let name: ObservedString

        /// What it is.
        public let kind: Observed<Kind>

        /// Whether a signature says that a program is this actor. False when only the place of its file does, where
        /// anyone who can write there can put another.
        public let isRecognizedBySignature: Bool

        /// Makes an actor.
        public init(id: CaptureActorID, name: ObservedString, kind: Observed<Kind>, isRecognizedBySignature: Bool) {
            self.id = id
            self.name = name
            self.kind = kind
            self.isRecognizedBySignature = isRecognizedBySignature
        }
    }

    /// A session that is running.
    public struct Session: Sendable, Hashable {
        /// Which session it is.
        public let id: SessionID

        /// Whose it is, as this session's own first process was recognized.
        public let actor: Actor

        /// The project's name, or `nil` when it has none. Untrusted: a folder's name, which anyone can choose.
        public let project: Observed<ObservedString?>

        /// Whether it is another person's, by the one definition the product has for that (filter-language.md §12.1).
        /// The caller gives this, and nothing here works it out. The login wins over the user it runs as: a session
        /// another person started with `sudo` is that person's, and one the person started with `sudo` is their own.
        public let isAnotherPersons: Observed<Bool>

        /// Makes a session.
        public init(
            id: SessionID,
            actor: Actor,
            project: Observed<ObservedString?>,
            isAnotherPersons: Observed<Bool>
        ) {
            self.id = id
            self.actor = actor
            self.project = project
            self.isAnotherPersons = isAnotherPersons
        }
    }

    /// One connection, for "Record this connection".
    public struct Connection: Sendable, Hashable {
        /// Which connection it is.
        public let id: ConnectionID

        /// What made it. One made inside an agent's or a bot's session is that agent's or bot's, whatever program
        /// made it (docs/decisions.md #98).
        public let kind: Observed<Kind>

        /// Whether it is another person's, as for a session. One made inside a session is as that session is, whatever
        /// user the program runs as: what an agent starts with `sudo` is still that agent's.
        public let isAnotherPersons: Observed<Bool>

        /// Makes a connection.
        public init(id: ConnectionID, kind: Observed<Kind>, isAnotherPersons: Observed<Bool>) {
            self.id = id
            self.kind = kind
            self.isAnotherPersons = isAnotherPersons
        }
    }

    /// The registry's entries.
    public let actors: [Actor]

    /// The sessions now running, of every person: one known to be another's is refused by name, not passed over.
    public let sessions: [Session]

    /// Makes the list of who may be named.
    public init(actors: [Actor], sessions: [Session]) {
        self.actors = actors
        self.sessions = sessions
    }
}

extension CaptureCandidates.Actor {
    /// Why a recording may not be for this actor, or `nil` when it may.
    var refusal: CaptureScopeRefusal.Reason? {
        kind.captureRefusal ?? (isRecognizedBySignature ? nil : .notVerified)
    }
}

extension Observed<CaptureCandidates.Kind> {
    /// Why a recording may not be for this kind of actor, or `nil` when it may.
    var captureRefusal: CaptureScopeRefusal.Reason? {
        switch self {
        case .known(.agent), .known(.bot): nil
        case .known(.browser): .browser
        case .known(.app): .notAnAgent
        case .unknown: .notKnown
        }
    }
}

extension CaptureCandidates.Session {
    /// Why a recording may not be for this session, or `nil` when it may. Only what is known to be another person's is
    /// refused for that.
    var refusal: CaptureScopeRefusal.Reason? {
        isAnotherPersons == .known(true) ? .anotherAccount : actor.refusal
    }
}

extension CaptureCandidates.Connection {
    /// Why a recording may not be for this connection, or `nil` when it may. Only what is known to be another person's
    /// is refused for that.
    var refusal: CaptureScopeRefusal.Reason? {
        isAnotherPersons == .known(true) ? .anotherAccount : kind.captureRefusal
    }
}
