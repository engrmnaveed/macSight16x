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

        /// The numeric account its first process runs as.
        public let account: Observed<UInt32>

        /// Makes a session.
        public init(
            id: SessionID,
            actor: Actor,
            project: Observed<ObservedString?>,
            account: Observed<UInt32>
        ) {
            self.id = id
            self.actor = actor
            self.project = project
            self.account = account
        }
    }

    /// One connection, for "Record this connection".
    public struct Connection: Sendable, Hashable {
        /// Which connection it is.
        public let id: ConnectionID

        /// What made it. One made inside an agent's or a bot's session is that agent's or bot's, whatever program
        /// made it (docs/decisions.md #98).
        public let kind: Observed<Kind>

        /// The numeric account of the program that made it.
        public let account: Observed<UInt32>

        /// Makes a connection.
        public init(id: ConnectionID, kind: Observed<Kind>, account: Observed<UInt32>) {
            self.id = id
            self.kind = kind
            self.account = account
        }
    }

    /// The numeric account of the person who records.
    public let account: UInt32

    /// The registry's entries.
    public let actors: [Actor]

    /// The sessions now running, of any account: one of another account is refused by name, not passed over.
    public let sessions: [Session]

    /// Makes the list of who may be named.
    public init(account: UInt32, actors: [Actor], sessions: [Session]) {
        self.account = account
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

extension Observed<UInt32> {
    /// Why a recording for `account` may not take in a program of this one, or `nil` when it may.
    func captureRefusal(for account: UInt32) -> CaptureScopeRefusal.Reason? {
        switch self {
        case .known(account): nil
        case .known: .anotherAccount
        case .unknown: .notKnown
        }
    }
}
