// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

/// What was observed of one program that may be an agent, as `PossibleAgentRule` reads it: the program, what it
/// started and which model providers it reached.
///
/// The candidate is the program that made the contact, wherever it runs: a command-line program started from a shell in
/// a terminal is the candidate itself, never the terminal, and never the app the system holds responsible for it.
/// `OwnProgram.topProcess(of:in:)` finds the candidate from the process that made a contact.
///
/// The caller gathers it and states every fact. One it does not have is `unknown`, never a default: the rule then says
/// that it cannot tell. Times are on the stream's clock.
public struct ProgramActivity: Sendable, Equatable {
    /// The candidate's process: for an app, the highest process whose program is in the app's bundle.
    public var candidate: ObservedProcess

    /// Every process seen below the candidate, ended ones included: its children, their children, and so on.
    public var below: [ObservedProcess]

    /// Which of `below` are in a session of an agent the registry knows: what they do is that agent's, also when its
    /// program is in the candidate's own bundle.
    public var inAgentsSessions: Set<ProcessKey>

    /// What the session seam says of the candidate (`SessionSource.attribution(of:)`).
    public var attribution: SessionAttribution

    /// Since when the candidate was seen running the program it runs now: its first sighting, or the moment it
    /// replaced its program. What came before belongs to the other program, and does not count.
    public var runsProgramSince: Date

    /// Whether it runs in another person's login. Root and the system's service accounts are not another person.
    public var isAnotherPersons: Observed<Bool>

    /// Whether it is a browser (`../decisions.md` #98). A browser's contacts need not be gathered: the rule never
    /// reads them.
    public var isBrowser: Observed<Bool>

    /// Whether the registry has an entry for it, of any kind; unknown while no registry file is in use.
    public var isInRegistry: Observed<Bool>

    /// The connections the candidate and the processes below it made to model providers; unknown while names are not
    /// covered, or the knowledge base or its check against the public suffix list cannot be used.
    public var contacts: Observed<[ModelProviderContact]>

    /// Makes an activity. Every fact is asked for.
    public init(
        candidate: ObservedProcess,
        below: [ObservedProcess],
        inAgentsSessions: Set<ProcessKey>,
        attribution: SessionAttribution,
        runsProgramSince: Date,
        isAnotherPersons: Observed<Bool>,
        isBrowser: Observed<Bool>,
        isInRegistry: Observed<Bool>,
        contacts: Observed<[ModelProviderContact]>
    ) {
        self.candidate = candidate
        self.below = below
        self.inAgentsSessions = inAgentsSessions
        self.attribution = attribution
        self.runsProgramSince = runsProgramSince
        self.isAnotherPersons = isAnotherPersons
        self.isBrowser = isBrowser
        self.isInRegistry = isInRegistry
        self.contacts = contacts
    }
}
