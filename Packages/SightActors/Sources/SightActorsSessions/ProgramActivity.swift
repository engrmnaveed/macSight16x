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

    /// For an app, which of its own processes below (`OwnProgram.isSameApp(_:as:)`) are in a session of an agent the
    /// registry knows: what they do is that agent's. A program that is no app has none.
    ///
    /// Unknown while the session seam has no answer for one of them, or one of no session that may have lost one. A
    /// process the seam no longer holds keeps the answer it had.
    public var inAgentsSessions: Observed<Set<ProcessKey>>

    /// What the session seam says of the candidate (`SessionSource.attribution(of:)`).
    public var attribution: SessionAttribution

    /// Since when the candidate was seen running the program it runs now: its first sighting, or the moment it
    /// replaced its program. What came before belongs to the other program, and does not count.
    public var runsProgramSince: Date

    /// Whether it runs in another person's login. Root and the system's service accounts are not another person.
    public var isAnotherPersons: Observed<Bool>

    /// Whether it is a browser, and what says so. A browser of either kind is never proposed, so its contacts are never
    /// gathered: where a browser connected is shown in Network and the inspector only (`../decisions.md` #98).
    public var browser: Observed<BrowserStanding>

    /// Whether the registry has an entry for it, of any kind; unknown while no registry file is in use.
    public var isInRegistry: Observed<Bool>

    /// What the person said the candidate is (`ToldRecognizer.answer(about:)`), `.known(nil)` if nothing; unknown until
    /// what they said was read, and while it cannot be. For a program with nothing to keep an answer by, what they
    /// said of this very process.
    public var personsAnswer: Observed<PersonsAnswer?>

    /// The connections the candidate and the processes below it made to model providers, a browser's left out; unknown
    /// while names are not covered, or the knowledge base or its check against the public suffix list cannot be used.
    public var contacts: Observed<[ModelProviderContact]>

    /// Makes an activity. Every fact is asked for.
    public init(
        candidate: ObservedProcess,
        below: [ObservedProcess],
        inAgentsSessions: Observed<Set<ProcessKey>>,
        attribution: SessionAttribution,
        runsProgramSince: Date,
        isAnotherPersons: Observed<Bool>,
        browser: Observed<BrowserStanding>,
        isInRegistry: Observed<Bool>,
        personsAnswer: Observed<PersonsAnswer?>,
        contacts: Observed<[ModelProviderContact]>
    ) {
        self.candidate = candidate
        self.below = below
        self.inAgentsSessions = inAgentsSessions
        self.attribution = attribution
        self.runsProgramSince = runsProgramSince
        self.isAnotherPersons = isAnotherPersons
        self.browser = browser
        self.isInRegistry = isInRegistry
        self.personsAnswer = personsAnswer
        self.contacts = contacts
    }
}
