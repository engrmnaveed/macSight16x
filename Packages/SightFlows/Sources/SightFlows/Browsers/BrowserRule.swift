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
    /// Its program is in a listed browser's place, and nothing is known for sure of who signed it
    /// (`BrowserList.countsAsUnread(_:)`). It is taken for the browser's until its signature says that it is somebody
    /// else's. A real browser can stay so for days, as one that was updated and not opened again (**Verify**, store.md
    /// §15.9).
    case unreadInPlace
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
    let program: FlowProgram

    /// Whether the answer names no session and may have lost one.
    let mayHaveLostSession: Bool

    /// What an attribution says.
    init(_ attribution: FlowAttribution) {
        actor = attribution.actor.key
        rootProgram = attribution.rootProgram
        program = attribution.program
        mayHaveLostSession = attribution.joinFlags.contains(.mayHaveLostSession)
    }

    /// Whether the program that connects is the actor itself: the very program, or one in the app's bundle. A program
    /// elsewhere that connects for the app, as WebKit's does for a web view, is not.
    var isActorsOwnProgram: Bool {
        guard let place = actor.path, let path = program.path.value, !path.isTruncated else { return false }
        return BrowserPlaces.lies(path.untrusted.utf8, in: place)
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
    /// - The program is in a listed place, or its actor is, and it is signed by who signs the browser there: a
    ///   browser's. So is every such program where nobody can tell who that is. A program there that somebody else
    ///   signed is none for its place: anybody can put one into a copy of a browser, or have a browser start one.
    /// - The program itself is in a listed place, and its signature doesn't name who signs there but says nothing for
    ///   sure either (`saysWhose(_:)`): it counts as unread, and is not settled. So does one elsewhere whose file is
    ///   called like a listed program of macOS's.
    /// - The program's signature names a listed browser: a browser's, though the signature was not checked or no longer
    ///   matches the file, since it could still be one. It is not one when the check showed that the signature does not
    ///   lead to Apple, or it is ad hoc: anyone can write any name in those. Of the signer of a place the same holds.
    /// - The program's path or signature missing, where knowing it could give one of the two above: not settled. What
    ///   an app in a listed place started somewhere else is judged as any program is until its signature is read, but
    ///   not where it still stands under that app's name (`decision(for:storedFor:in:)`).
    /// - None of these, but the answer may have lost a session: not settled, since that may be a browser's. This is
    ///   asked last. What is a browser's by its own program is so whatever was lost, and is not waited for.
    static func decision(for evidence: BrowserEvidence, in list: BrowserList) -> BrowserDecision {
        if let program = evidence.rootProgram {
            return decision(forSessionOf: list.standing(of: program))
        }
        guard evidence.actor.kind != .notKnown else { return .actorNotKnown }
        let byProgram = decision(for: evidence.program, storedFor: evidence.actor, in: list)
        return byProgram.isKept && evidence.mayHaveLostSession ? .sessionMayBeLost : byProgram
    }

    /// Decides for a connection outside any session by the name that it stands under. Under a browser's own, that of an
    /// actor in a listed place, only a program that was read and is somebody else's is kept (`saysWhose(_:)`): of any
    /// other nobody can say that it isn't the browser's.
    ///
    /// It makes a difference only for what was attributed before the browser joined the list. Since then a program that
    /// it started from elsewhere, and that nobody has read, stands under a name of its own (`FlowJoiner`).
    static func decision(
        for program: FlowProgram,
        storedFor actor: ActorKey,
        in list: BrowserList
    ) -> BrowserDecision {
        let decision = decision(for: program, of: actor, in: list)
        return decision.isKept && !saysWhose(program.signing) && list.holds(actor) ? .mayBeBrowser : decision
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

    /// Decides by the program that connects and the actor it connects for, outside any session. Without an actor it is
    /// the program alone that is asked about.
    static func decision(for program: FlowProgram, of actor: ActorKey?, in list: BrowserList) -> BrowserDecision {
        let isCovered = [program.path.value.map { Array($0.untrusted.utf8) }, actor?.path].contains { path in
            path.map { list.places.cover($0, signing: program.signing) } ?? false
        }
        guard !isCovered else { return .browser }
        guard case let .known(path) = program.path else { return .mayBeBrowser }
        let isInPlace = list.places.hold(path.untrusted.utf8)
        switch program.signing {
        case let .known(signing):
            guard !isListed(signing, in: list) else { return .browser }
            guard !list.countsAsUnread(program) else { return isInPlace ? .unreadInPlace : .mayBeBrowser }
            return .kept(signing.validity == .anchoredToApple ? .signature : .path)
        case .unknown:
            guard !isInPlace else { return .unreadInPlace }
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
    static func isBrowsersOwn(_ program: FlowProgram, in list: BrowserList) -> Bool {
        if let path = program.path.value, list.places.cover(path.untrusted.utf8, signing: program.signing) {
            return true
        }
        guard let signing = program.signing.value else { return false }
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

    /// The same, of the programs on it that are macOS's. The reader says of no program that it is macOS's unless its
    /// signature was confirmed, so of one that was not only the file's name tells.
    static func couldBeListedOfMacOS(_ path: ObservedString, in list: BrowserList) -> Bool {
        list.signatures.contains { $0.teamIdentifier == nil && couldBe($0, path) }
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

    /// Whether a program's signature is that of whoever signs a browser's programs, and may be true. Of one whom nobody
    /// knows no signature is.
    static func isSigned(_ signing: SigningIdentity, by signer: BrowserSigner) -> Bool {
        guard mayBeTrue(signing) else { return false }
        return switch signer {
        case let .team(team): signing.teamIdentifier.map { isSame($0, team) } ?? false
        case .macOS: signing.isPlatformBinary
        case .notKnown: false
        }
    }

    /// Whether a program's signature names a listed browser and may be true. One without an identifier names none.
    private static func names(_ signature: BrowserSignature, _ signing: SigningIdentity) -> Bool {
        isSigned(signing, by: signature.teamIdentifier.map(BrowserSigner.team) ?? .macOS)
            && signing.signingIdentifier.map { isSame($0, signature.signingIdentifier) } ?? false
    }

    /// Whether what a signature says of its signer may be true. Anyone can write any name in one that was shown not to
    /// lead to Apple, or that is ad hoc.
    ///
    /// **One that is `invalid` or `notChecked` may be,** though nothing shows that it leads to Apple: such a program
    /// may be the browser's own, and in doubt less is kept. The two are treated alike.
    /// - `invalid`: the check failed. So it is of an app on the disk whose own program or `Info.plist` was changed, as
    ///   while it is being updated, and of a program that runs and whose own signature fails. So it is too of a program
    ///   that nobody signed, which names no one here (`SigningIdentity.ofNobody`).
    /// - `notChecked`: the check gave no answer, as for certificates that the system can make nothing of. The readers
    ///   say so only of a signature that names no team and is not macOS's, so it is no place's signer. One that names a
    ///   team comes from a damaged row in the store.
    ///
    /// A browser that was updated and not opened again is neither, and nor is one with a new file in its place that is
    /// only half written: nothing is read of the signature, and it counts as unread.
    ///
    /// Nothing here keeps a made-up signature from naming a team and being taken for that team's. macOS does: it ended
    /// each such program that was tried as it started (macOS 27.2). **Verify** on macOS 26 (store.md §15.9).
    private static func mayBeTrue(_ signing: SigningIdentity) -> Bool {
        signing.validity != .validWithoutAppleAnchor && !signing.isAdHoc
    }

    /// Whether what was read of a program's signature says for sure whose it is or isn't. The check confirmed it: it is
    /// intact and that of the program that runs, whoever made it, and whether it leads to Apple or not. Or nobody
    /// signed the program, by the kernel's own word (`SigningIdentity.ofNobody`).
    ///
    /// All else was read of the file at the program's path. A browser's file that is being written over while the
    /// browser runs can name any team, or none.
    static func saysWhose(_ signing: FlowFact<SigningIdentity>) -> Bool {
        switch signing.value?.validity {
        case .anchoredToApple, .validWithoutAppleAnchor: true
        case .invalid, .notChecked: signing.value == .ofNobody
        case nil: false
        }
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
