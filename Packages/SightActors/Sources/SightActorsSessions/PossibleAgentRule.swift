// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

/// The rule for when a program the registry does not know is proposed as a possible agent (ACT-5, actors-and-agents
/// §5).
///
/// A program is proposed when it itself reached a model provider and, within ten minutes of that contact, was seen to
/// start three different programs or a shell. Its own contacts are those of the candidate's process and, for an app, of
/// the processes below it that run the app (`OwnProgram.isSameApp(_:as:)`); a tool's contact is the tool's. Its tools
/// are the other programs those same processes started, none from the app's own bundle. A shell, an interpreter or a
/// launcher stands alone, and is never the app that ships it: it runs whatever it is given.
///
/// What is never judged is said first, whatever the evidence: another person's program, a browser the registry lists, a
/// part of macOS, a program in an agent's session, and one the registry knows. Then any fact that is missing: the rule
/// never proposes on a guess, and never reads a missing fact as "not one".
///
/// It is pure: it reads no clock, keeps nothing and remembers no answer. The four constants are starting values, to
/// check on real installs.
public enum PossibleAgentRule {
    /// How long the window is, in seconds, that the contact and the tools must share. Exactly this long still counts.
    public static let window: TimeInterval = 10 * 60

    /// How many different programs are enough.
    public static let distinctTools = 3

    /// How many different shells are enough by themselves.
    public static let distinctShells = 1

    /// How many of the programs it started a proposal lists. The rest are counted.
    public static let toolsKept = 32

    /// What the rule says of a program.
    public static func finding(for activity: ProgramActivity) -> PossibleAgentFinding {
        if let reason = exclusion(of: activity) {
            return .notProposed(reason)
        }
        if let fact = missingFact(in: activity) {
            return .notKnown(fact)
        }
        guard case let .known(agents) = activity.inAgentsSessions else { return .notKnown(.session) }
        guard case let .known(contacts) = activity.contacts else { return .notKnown(.modelProviders) }
        let work = ProgramWork(of: activity, contacts: contacts, inAgentsSessions: agents)
        guard !work.contacts.isEmpty else { return .notProposed(.noProviderSeen) }
        guard work.hasEnoughToolsAroundAContact else { return .notProposed(.tooFewToolsSeen) }
        return .possibleAgent(PossibleAgentProposal(
            process: activity.candidate.key,
            program: OwnProgram.actor(of: activity.candidate),
            knownBy: knownBy(activity.candidate),
            providers: work.providers,
            tools: Array(work.tools.prefix(toolsKept)),
            toolsLeftOut: max(0, work.tools.count - toolsKept)
        ))
    }

    /// Why the program is never judged, if a fact that is known says so.
    private static func exclusion(of activity: ProgramActivity) -> PossibleAgentFinding.NotProposed? {
        if activity.isAnotherPersons == .known(true) {
            return .anotherPersons
        }
        // Not one only registered to open web links: an app says that of itself, and could silence the rule with it.
        if activity.browser == .known(.inTheRegistry) {
            return .browser
        }
        if platformClaim(of: activity.candidate) == .anchoredToApple {
            return .partOfMacOS
        }
        if answer(in: activity)?.attribution.session != nil {
            return .inASession
        }
        if activity.isInRegistry == .known(true) {
            return .inTheRegistry
        }
        return nil
    }

    /// The first fact the rule needs and does not have, its contacts aside.
    private static func missingFact(in activity: ProgramActivity) -> PossibleAgentFinding.MissingFact? {
        if !activity.isAnotherPersons.isKnown {
            return .person
        }
        if !activity.browser.isKnown {
            return .browser
        }
        if !activity.candidate.signing.isKnown || platformClaim(of: activity.candidate) == .notChecked {
            return .signer
        }
        // A walk cut short may have missed an agent above the candidate, whoever the answer names.
        guard let answer = answer(in: activity), !answer.mayHaveLostSession, answer.attribution.walkEnd == .launchd,
              activity.inAgentsSessions.isKnown
        else { return .session }
        if !activity.isInRegistry.isKnown {
            return .registry
        }
        guard case let .known(path) = activity.candidate.executablePath, !path.isTruncated else { return .program }
        return nil
    }

    /// How far the signature was checked of a program that says it is part of macOS, or `nil` if it does not say so.
    /// Whoever signs a file writes that flag, so it counts only on a signature anchored to Apple, as the resolver
    /// reads it.
    private static func platformClaim(of candidate: ObservedProcess) -> SignatureValidity? {
        guard case let .known(signing) = candidate.signing, signing.isPlatformBinary else { return nil }
        return signing.validity
    }

    /// The seam's answer about the candidate, if there is one. One about another process says nothing of it.
    private static func answer(in activity: ProgramActivity) -> ProcessAnswer? {
        guard case let .answered(answer) = activity.attribution,
              answer.attribution.process == activity.candidate.key
        else { return nil }
        return answer
    }

    /// What Sight could know the program by the next time. A signature counts as it does for the registry
    /// (`AgentMatcher`): anchored to Apple, not ad hoc, with a team; and only whole, since a cut one names nobody.
    private static func knownBy(_ candidate: ObservedProcess) -> PossibleAgentProposal.KnownBy {
        if case let .known(path) = candidate.executablePath, ScriptRunner(programAt: path) != nil {
            return .sharedInterpreter
        }
        guard case let .known(signing) = candidate.signing,
              signing.validity == .anchoredToApple, !signing.isAdHoc,
              let team = signing.teamIdentifier, isWhole(team), isWhole(signing.signingIdentifier)
        else { return .noTrustedSignature }
        return .signature
    }

    /// Whether an identifier is there and was not cut.
    private static func isWhole(_ text: ObservedString) -> Bool {
        !text.isTruncated && !text.untrusted.isEmpty
    }
}
