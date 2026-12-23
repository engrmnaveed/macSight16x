// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// Whether a connection's far end may be stored, and if not, why (`../decisions.md` #98).
enum BrowserDecision: Sendable, Hashable {
    /// What says that a connection is no browser's.
    enum Ground: Sendable, Hashable, CaseIterable {
        /// It is an agent's or a bot's activity, whatever program made it.
        case session
        /// The program's verified signature, which is no listed browser's.
        case signature
        /// Only where the program is, or what its file is called: its signature is missing or could not be verified.
        /// The weaker evidence, and counted apart (`FlowCounts.FarEndsKept`).
        case path
    }

    /// It is stored like any connection's.
    case kept(Ground)
    /// The connection is a listed browser's, outside any session.
    case browser
    /// It could be a listed browser's: a signature that would say so, or the program's path, is not known.
    case mayBeBrowser
    /// Nothing is known about who made it, so nothing says it is not a browser's.
    case actorNotKnown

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

/// What the decision about a connection rests on: its actor, and its own program's path and signature.
struct BrowserEvidence: Sendable, Hashable {
    /// Who the connection is attributed to.
    let actor: ActorKey

    /// The connection's own program.
    let path: FlowFact<ObservedString>

    /// Who signed that program.
    let signing: FlowFact<SigningIdentity>

    /// What an attribution says. A connection whose process is not known has a program that is not known.
    init(_ attribution: FlowAttribution) {
        actor = attribution.actor.key
        path = attribution.process?.path ?? .unknown(.notReported)
        signing = attribution.process?.signing ?? .unknown(.notReported)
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
    /// - A connection of an agent's or a bot's session is that agent's activity, a browser it runs included: kept.
    /// - Nothing known about the actor: not settled, since it may be a browser's.
    /// - The actor's bundle, or the program itself, inside a listed bundle: a browser's.
    /// - The program's signature names a listed browser: a browser's, though the signature was not checked or no longer
    ///   matches the file, since it could still be one. It is not one when the check showed that the signature does not
    ///   lead to Apple, or it is ad hoc: anyone can write any name in those.
    /// - The program's path or signature missing, where knowing it could give one of the two above: not settled.
    static func decision(for evidence: BrowserEvidence, in list: BrowserList) -> BrowserDecision {
        guard evidence.actor.kind != .registryAgent else { return .kept(.session) }
        guard evidence.actor.kind != .notKnown else { return .actorNotKnown }
        guard !list.holds(evidence.actor) else { return .browser }
        return decision(forProgramAt: evidence.path, signing: evidence.signing, in: list)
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
            guard !list.signatures.contains(where: { names($0, signing) }) else { return .browser }
            return .kept(signing.validity == .anchoredToApple ? .signature : .path)
        case .unknown:
            return list.signatures.contains { couldBe($0, path) } ? .mayBeBrowser : .kept(.path)
        }
    }

    /// Whether a program's signature names a listed browser and may be true.
    private static func names(_ signature: BrowserSignature, _ signing: SigningIdentity) -> Bool {
        guard signing.validity != .validWithoutAppleAnchor, !signing.isAdHoc,
              isSame(signing.signingIdentifier, signature.signingIdentifier)
        else { return false }
        guard let team = signature.teamIdentifier else { return signing.isPlatformBinary }
        return signing.teamIdentifier.map { isSame($0, team) } ?? false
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
