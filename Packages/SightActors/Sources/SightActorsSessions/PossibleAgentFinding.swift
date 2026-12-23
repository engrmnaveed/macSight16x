// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// What the rule for possible agents says of one program (`PossibleAgentRule`).
public enum PossibleAgentFinding: Sendable, Hashable {
    /// It may be an agent: the person is asked what it is. It is never called an agent, and nothing is enforced on it.
    case possibleAgent(PossibleAgentProposal)

    /// It is not proposed, and why.
    case notProposed(NotProposed)

    /// Sight cannot tell, and which fact is missing. Never read it as "not one".
    case notKnown(MissingFact)

    /// Why a program is not proposed.
    public enum NotProposed: Sendable, Hashable, CaseIterable {
        /// It runs in another person's login, which Sight never judges.
        case anotherPersons
        /// It is a browser: the registry lists it, or it is registered to open web links.
        case browser
        /// It is part of macOS, by a signature that verifies.
        case partOfMacOS
        /// It is in a session of an agent the registry knows or the person told Sight about: what it does is that
        /// agent's.
        case inASession
        /// The person said what it is.
        case answered
        /// The registry knows it, as an agent, a bot or an app.
        case inTheRegistry
        /// It was not seen to reach a model provider itself.
        case noProviderSeen
        /// It was not seen to start enough other programs within the window around a contact.
        case tooFewToolsSeen
    }

    /// A fact the rule needs and was not given.
    public enum MissingFact: Sendable, Hashable, CaseIterable {
        /// Whose login it runs in.
        case person
        /// Whether it is a browser.
        case browser
        /// Who signed it, so whether it is part of macOS: not reported, or it says so and that was not checked.
        case signer
        /// Whether it, or a process of its own app below it, is in a session: not worked out yet, or it may have been
        /// in one Sight lost sight of.
        case session
        /// Whether the registry knows it: no registry file is in use.
        case registry
        /// Whether the person said what it is: what they said is not read yet, or cannot be.
        case answers
        /// Which program it runs, or its whole path.
        case program
        /// Which model providers it reached: names are not covered, or the knowledge base cannot be used.
        case modelProviders
    }
}
