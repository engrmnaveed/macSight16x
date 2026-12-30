// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Which of the person's apps have an agent inside at one moment, and so the mark "Agent inside" (M2-41): one that a
/// session going on runs inside, for as long as both run, and one with an agent of its own that nothing tells apart
/// from it (`RegistryEntry.hasOwnAgent`).
///
/// **A marked app is an app.** The mark says something of it, and changes nothing else: not its kind, no count, no
/// scope, and not whose any connection is. An agent that Sight can tell apart has its own row and its own connections,
/// also while it runs inside a marked app.
public struct AgentsInside: Sendable, Equatable {
    /// Why an app has the mark.
    public struct Mark: Sendable, Equatable {
        /// The agents and bots that run inside it, each once however many sessions it has there, the one that began
        /// first before the others.
        let running: [Subject]

        /// Whether it has an agent of its own, whose doings are told as the app's.
        let hasOwn: Bool
    }

    /// Where no session is known to go on, as before the first look: an app with an agent of its own has its mark all
    /// the same.
    public static let none = AgentsInside([])

    private let running: [ActorID: [Subject]]

    /// Reads who runs inside which app from the sessions that go on (`OngoingSession.hostApp`).
    public init(_ sessions: [OngoingSession]) {
        let inOrder = sessions.enumerated().sorted {
            ($0.element.start.firstSeen, $0.offset) < ($1.element.start.firstSeen, $1.offset)
        }
        var running: [ActorID: [Subject]] = [:]
        for (_, session) in inOrder {
            guard let app = session.hostApp,
                  running[app]?.contains(where: { $0.id == session.subject.id }) != true else { continue }
            running[app, default: []].append(session.subject)
        }
        self.running = running
    }

    /// The mark of one of the day's actors, or `nil` for one that has none: only an app of the person's has one, and
    /// never the same app as another account runs it.
    func mark(of actor: Subject) -> Mark? {
        guard actor.kind == .app, actor.account == .person else { return nil }
        let inside = running[actor.id] ?? []
        return inside.isEmpty && !actor.hasOwnAgent ? nil : Mark(running: inside, hasOwn: actor.hasOwnAgent)
    }
}

private extension Subject {
    /// Whether the registry says that it is an app with an agent of its own. It is known by the entry that recognized
    /// it, and never by an observed name.
    var hasOwnAgent: Bool {
        guard case let .registered(entry) = name else { return false }
        return entry.hasOwnAgent
    }
}

extension AgentsInside: PlaceholderPrinting {
    /// A fixed placeholder. The names are never printed.
    public static let placeholder = "<agents inside>"
}

extension AgentsInside.Mark: PlaceholderPrinting {
    /// A fixed placeholder. The names are never printed.
    public static let placeholder = "<agent inside>"
}
