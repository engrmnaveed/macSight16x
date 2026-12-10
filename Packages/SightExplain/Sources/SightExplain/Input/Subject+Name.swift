// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

public extension Subject {
    /// What a subject is called, before a sentence makes a `SentenceName` of it.
    enum Name: Sendable, Equatable {
        /// An entry of the agent registry, which the registry's reader validated. Its name is made with
        /// `SentenceName(agent:)`, and is never marked as reading like another.
        case registered(RegistryEntry)
        /// A name as observed: an app's, a program's, or the name of an agent the person confirmed that the registry
        /// does not list. It is marked against the reserved names when a sentence is built.
        case observed(ObservedString)
        /// No name: macOS, which a sentence names itself, or a subject nothing is known about.
        case unnamed
    }
}

extension Subject.Name {
    /// Whether this is a registry entry's name.
    var isRegistered: Bool {
        if case .registered = self {
            true
        } else {
            false
        }
    }

    /// Whether this kind of name goes with `kind`.
    func fits(_ kind: Subject.Kind) -> Bool {
        switch (kind, self) {
        case (.app, .registered), (.app, .observed),
             (.agent, .registered), (.agent, .observed),
             (.bot, .registered), (.bot, .observed),
             (.possibleAgent, .observed), (.program, .observed),
             (.system, .unnamed), (.notKnown, .unnamed):
            true
        default:
            false
        }
    }
}

extension Subject.Name: PlaceholderPrinting {
    /// A fixed placeholder. The name is never printed.
    public static let placeholder = "<subject name>"
}
