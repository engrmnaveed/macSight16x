// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// Whether a connection's far end may be stored, and if not, why (`../decisions.md` #98).
enum BrowserDecision: Sendable, Hashable {
    /// What says that a connection is no browser's.
    enum Ground: Sendable, Hashable, CaseIterable {
        /// It is an agent's or a bot's activity, whatever program made it, and the session is no browser's.
        case session
        /// The program's verified signature, which is no listed browser's.
        case signature
        /// Only where the program is, or what its file is called: its signature is missing or could not be verified.
        /// The weaker evidence, and counted apart (`FlowCounts.FarEndsKept`).
        case path
    }

    /// It is stored like any connection's.
    case kept(Ground)
    /// The connection is a listed browser's, or of a session that is one's.
    case browser
    /// It could be a listed browser's: a signature that would say so, or the program's path, is not known.
    case mayBeBrowser
    /// Nothing is known about who made it, so nothing says it is not a browser's.
    case actorNotKnown
    /// It is of an agent's or a bot's session, and nothing is known of the program the session was recognized by. That
    /// is said of one answer and not of the session: another may know it. So it takes nothing back.
    case rootNotKnown
    /// Nothing about its program says that it is a browser's, but the answer names no session and says that it may have
    /// lost one, which may have been a browser's. That too is said of one answer, and takes nothing back that had its
    /// final one.
    case sessionMayBeLost

    /// Whether the far end is stored.
    var isKept: Bool {
        guard case .kept = self else { return false }
        return true
    }

    /// Whether a browser is ruled in or ruled out. Until it is, the connection is held (`FlowLimits.hold`).
    var isSettled: Bool {
        isKept || self == .browser
    }
}

/// What the decision about a connection rests on: in an agent's or a bot's session the program the session was
/// recognized by, and outside one its actor and its own program's path and signature.
struct BrowserEvidence: Sendable, Hashable {
    /// Who the connection is attributed to.
    let actor: ActorKey

    /// The program its session was recognized by, or `nil` outside every session.
    let rootProgram: FlowRootProgram?

    /// The connection's own program.
    let path: FlowFact<ObservedString>

    /// Who signed that program.
    let signing: FlowFact<SigningIdentity>

    /// Whether the answer names no session and may have lost one.
    let mayHaveLostSession: Bool

    /// What an attribution says. A connection whose process is not known has a program that is not known.
    init(_ attribution: FlowAttribution) {
        actor = attribution.actor.key
        rootProgram = attribution.rootProgram
        path = attribution.process?.path ?? .unknown(.notReported)
        signing = attribution.process?.signing ?? .unknown(.notReported)
        mayHaveLostSession = attribution.joinFlags.contains(.mayHaveLostSession)
    }

    /// Whether the program that connects is the actor itself: the very program, or one in the app's bundle. A program
    /// elsewhere that connects for the app, as WebKit's does for a web view, is not.
    var isActorsOwnProgram: Bool {
        guard case let .known(path) = path, !path.isTruncated else { return false }
        return switch actor.kind {
        case .appBundle, .programPath: BrowserList.lies(path.untrusted.utf8, in: [actor.payload])
        case .registryAgent, .system, .notKnown: false
        }
    }
}

extension BrowserEvidence: RedactedPrinting {
    /// A fixed placeholder. The paths and the signature are never printed.
    static let placeholder = "<browser evidence>"
}

/// The one rule that says whose far ends are not stored.
///
/// It is asked before anything of a connection is queued for the store. When in doubt it keeps less, and the answer
/// only ever goes one way: a far end that was not kept is never stored later, whatever is learned.
enum BrowserRule {
    /// Decides for one connection.
    ///
    /// - A connection of an agent's or a bot's session goes by the program the session was recognized by
    ///   (`BrowserList.standing(of:)`), and never by the program that connects. Is that a listed browser, the session
    ///   is a browser's. Is it none, everything the session does is that agent's activity, a browser it runs included:
    ///   kept. Is it not known, not settled.
    /// - Nothing known about the actor: not settled, since it may be a browser's.
    /// - The actor's bundle, or the program itself, inside a listed bundle: a browser's.
    /// - The program's signature names a listed browser: a browser's, though the signature was not checked or no longer
    ///   matches the file, since it could still be one. It is not one when the check showed that the signature does not
    ///   lead to Apple, or it is ad hoc: anyone can write any name in those.
    /// - The program's path or signature missing, where knowing it could give one of the two above: not settled.
    /// - None of these, but the answer may have lost a session: not settled, since that may be a browser's. This is
    ///   asked last. What is a browser's by its own program is so whatever was lost, and is not waited for.
    static func decision(for evidence: BrowserEvidence, in list: BrowserList) -> BrowserDecision {
        if let program = evidence.rootProgram {
            return decision(forSessionOf: list.standing(of: program))
        }
        guard evidence.actor.kind != .notKnown else { return .actorNotKnown }
        guard !list.holds(evidence.actor) else { return .browser }
        let byProgram = decision(forProgramAt: evidence.path, signing: evidence.signing, in: list)
        return byProgram.isKept && evidence.mayHaveLostSession ? .sessionMayBeLost : byProgram
    }

    /// Decides for every connection of a session, by what the list says of it.
    private static func decision(forSessionOf standing: SessionBrowserStanding) -> BrowserDecision {
        switch standing {
        case .listedBySignature, .inDefaultBrowser, .inAddedApp: .browser
        case .notABrowser: .kept(.session)
        // Only the store lets go of a path, so no answer of the session engine has the second.
        case .mayBeABrowser, .pathGoneByAge: .mayBeBrowser
        case .rootNotKnown: .rootNotKnown
        }
    }

    /// Decides by the program alone, for a connection outside any session whose actor is known and no listed browser.
    static func decision(
        forProgramAt path: FlowFact<ObservedString>,
        signing: FlowFact<SigningIdentity>,
        in list: BrowserList
    ) -> BrowserDecision {
        guard case let .known(path) = path else { return .mayBeBrowser }
        if list.holds(path.untrusted.utf8) {
            return .browser
        }
        switch signing {
        case let .known(signing):
            guard !isListed(signing, in: list) else { return .browser }
            return .kept(signing.validity == .anchoredToApple ? .signature : .path)
        case .unknown:
            return couldBeListed(path, in: list) ? .mayBeBrowser : .kept(.path)
        }
    }

    /// Whether a program's signature names a listed browser and may be true.
    static func isListed(_ signing: SigningIdentity, in list: BrowserList) -> Bool {
        list.hasSignature { names($0, signing) }
    }

    /// Whether a program's signature is one of these and may be true.
    static func isAmong(_ signatures: Set<BrowserSignature>, _ signing: SigningIdentity) -> Bool {
        signatures.contains { names($0, signing) }
    }

    /// Whether a program is a listed browser's by where it is or by its signature, and not only what connects for the
    /// web pages of other apps.
    static func isBrowsersOwn(
        _ path: FlowFact<ObservedString>,
        _ signing: FlowFact<SigningIdentity>,
        in list: BrowserList
    ) -> Bool {
        if let path = path.value, list.holds(path.untrusted.utf8) {
            return true
        }
        guard let signing = signing.value else { return false }
        return list.hasSignature { $0.kind == .browser && names($0, signing) }
    }

    /// Whether a program whose signature is missing could be a listed one, by what its file is called.
    static func couldBeListed(_ path: ObservedString, in list: BrowserList) -> Bool {
        list.hasSignature { couldBe($0, path) }
    }

    /// The same, of Sight's own list alone.
    static func couldBeOnOwnList(_ path: ObservedString, of list: BrowserList) -> Bool {
        list.signatures.contains { couldBe($0, path) }
    }

    /// Whether no list can name one of two signatures and not the other.
    static func isSameSigner(_ one: SigningIdentity, _ other: SigningIdentity) -> Bool {
        guard mayBeTrue(one) || mayBeTrue(other) else { return true }
        return mayBeTrue(one) == mayBeTrue(other)
            && one.isPlatformBinary == other.isPlatformBinary
            && isSameText(one.signingIdentifier, other.signingIdentifier)
            && isSameText(one.teamIdentifier, other.teamIdentifier)
    }

    /// Whether two observed texts, or their absence, are one, byte for byte: Swift's `==` takes text that only looks
    /// the same as equal.
    static func isSameText(_ one: ObservedString?, _ other: ObservedString?) -> Bool {
        guard let one, let other else { return one == nil && other == nil }
        return one.isTruncated == other.isTruncated && one.untrusted.utf8.elementsEqual(other.untrusted.utf8)
    }

    /// Whether a program's signature names a listed browser and may be true.
    private static func names(_ signature: BrowserSignature, _ signing: SigningIdentity) -> Bool {
        guard mayBeTrue(signing), isSame(signing.signingIdentifier, signature.signingIdentifier) else { return false }
        guard let team = signature.teamIdentifier else { return signing.isPlatformBinary }
        return signing.teamIdentifier.map { isSame($0, team) } ?? false
    }

    /// Whether what a signature says of its signer may be true. Anyone can write any name in one that was shown not to
    /// lead to Apple, or that is ad hoc.
    private static func mayBeTrue(_ signing: SigningIdentity) -> Bool {
        signing.validity != .validWithoutAppleAnchor && !signing.isAdHoc
    }

    /// Whether a program whose signature is missing could be the one: its file has the name the probe read, or no name
    /// was read.
    private static func couldBe(_ signature: BrowserSignature, _ path: ObservedString) -> Bool {
        guard let name = signature.programName, !path.isTruncated else { return true }
        let file = path.untrusted.utf8.split(separator: UInt8(ascii: "/"), omittingEmptySubsequences: false).last
        return file?.elementsEqual(name.utf8) ?? true
    }

    /// Observed text against a listed identifier, by bytes. Text that was cut never matches.
    private static func isSame(_ observed: ObservedString, _ listed: String) -> Bool {
        !observed.isTruncated && observed.untrusted.utf8.elementsEqual(listed.utf8)
    }
}
