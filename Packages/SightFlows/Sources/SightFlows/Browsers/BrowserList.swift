// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

/// A browser known by who signed it: identifiers read with the probe on a real install, never guessed (CLAUDE.md hard
/// rule 8), as for a program that does a browser's networking outside the browser's own bundle.
public struct BrowserSignature: Sendable, Hashable {
    /// The team that signs it, or `nil` for a program that is part of macOS.
    public let teamIdentifier: String?

    /// The identifier in its signature.
    public let signingIdentifier: String

    /// Its program's file name, when the probe read one. It never makes a match: it only says which programs whose
    /// signature is missing could be this one. `nil` says any could.
    public let programName: String?

    /// What it is the signature of. Where what connects for the web pages of other apps goes is not kept either, but no
    /// connection is called a browser's for it.
    public let kind: BrowserEntry.Kind

    /// Makes a signature to match, a browser's where nothing else is said.
    public init(
        teamIdentifier: String?,
        signingIdentifier: String,
        programName: String?,
        kind: BrowserEntry.Kind = .browser
    ) {
        self.teamIdentifier = teamIdentifier
        self.signingIdentifier = signingIdentifier
        self.programName = programName
        self.kind = kind
    }
}

/// Which apps and programs Sight treats as web browsers (`../decisions.md` #98, #175), in three ways and no other:
/// those of Sight's own list, by the signatures read with the probe (`BrowserCatalog`); the person's default browser;
/// and the apps they added. That an app has registered itself as able to open web links puts it on no list.
///
/// Where an app on the list is, its place, covers those of its programs that are signed by who signs the browser there
/// (`BrowserPlaces`). A program there that somebody else signed, as macOS confirms, or that nobody signed, is an actor
/// of its own (`FlowJoiner`), and where it connects is stored: putting it into a browser, or having a browser start
/// it, does not hide it.
///
/// A path is observed text and is compared by its bytes, with no resolving of links and no folding: whoever makes the
/// list gives each path in the form a provider reports it. A browser that is not on the list is stored like any app
/// until the list is fixed (store.md §15.8).
public struct BrowserList: Sendable, Hashable {
    /// A missing catalog cannot be made good by a default browser or by additions.
    public private(set) var canRecord: Bool

    /// Where the apps are, the default browser among them.
    let places: BrowserPlaces

    /// Which of the places are the default browser's: each copy of it that is known.
    let defaultBrowsers: BrowserPlaces

    /// The signatures of Sight's own list.
    let signatures: Set<BrowserSignature>

    /// By what the default browser's own program is known wherever it is, and the same of the other apps that are on
    /// the list by the person's hand. They stand apart from Sight's own so that a session's page can say which list
    /// names its program (`standing(of:)`).
    let personsSignatures: PersonsSignatures

    /// The signatures of the person's own browsers, compared with every session's root program.
    struct PersonsSignatures: Sendable, Hashable {
        var ofDefault: Set<BrowserSignature> = []
        var ofAdded: Set<BrowserSignature> = []
    }

    /// Makes the list to use with a registry, from the apps as they were found, one for each place that a copy of an
    /// app has:
    ///
    /// - `own`: the browsers of Sight's own list, each with the signer that is listed for it;
    /// - `defaultBrowser`: the person's, or none when macOS named none;
    /// - `added`: the other apps on the list by the person's hand, an earlier default browser among them
    ///   (`../decisions.md` #185);
    /// - `addedNow`: where those are of which another build is there today, with who signs that one. Only the place is
    ///   on the list by it. Were that build's signature too, whoever puts an app there would have its program covered
    ///   anywhere;
    /// - `pair`: gives the signatures of Sight's own list, and was asked whether an agent and a browser are one program
    ///   (`AgentsAndBrowsers`).
    ///
    /// The signer of an app of the person's is the team of its own program, where that is known. Two of them at one
    /// place, or one and a browser of Sight's own, have the signers of both.
    public init(
        own: some Sequence<BrowserPlace>,
        defaultBrowser: some Collection<BrowserApp>,
        added: some Collection<BrowserApp>,
        addedNow: [BrowserPlace] = [],
        signaturesOf pair: AgentsAndBrowsers
    ) {
        let defaultPlaces = defaultBrowser.map { BrowserPlace($0) }
        self.init(
            places: BrowserPlaces(Array(own) + defaultPlaces + added.map { BrowserPlace($0) } + addedNow),
            defaultBrowsers: BrowserPlaces(defaultPlaces),
            signatures: Set(pair.browsers),
            personsSignatures: PersonsSignatures(
                ofDefault: Set(defaultBrowser.compactMap(\.signature)), ofAdded: Set(added.compactMap(\.signature))
            )
        )
        canRecord = pair.hasCatalog
    }

    /// Makes a list. A path that cannot name a bundle is left out: a relative one, `/` itself, or one that was cut.
    /// `signer` signs the browsers at all of them.
    ///
    /// Only for tests: signatures given here were asked about by nobody.
    init(
        defaultBrowser: ObservedString? = nil,
        bundlePaths: some Sequence<ObservedString>,
        signer: BrowserSigner = .notKnown,
        signatures: some Sequence<BrowserSignature>,
        personsSignatures: PersonsSignatures = PersonsSignatures()
    ) {
        func places(_ paths: [ObservedString]) -> [BrowserPlace] {
            paths.compactMap(Self.bundle).map { BrowserPlace(path: $0, signer: signer) }
        }
        let defaultPlaces = places([defaultBrowser].compactMap(\.self))
        self.init(
            places: BrowserPlaces(defaultPlaces + places(Array(bundlePaths))),
            defaultBrowsers: BrowserPlaces(defaultPlaces),
            signatures: Set(signatures),
            personsSignatures: personsSignatures
        )
    }

    private init(
        places: BrowserPlaces,
        defaultBrowsers: BrowserPlaces,
        signatures: Set<BrowserSignature>,
        personsSignatures: PersonsSignatures
    ) {
        self.places = places
        canRecord = !signatures.isEmpty || places != BrowserPlaces([])
        self.defaultBrowsers = defaultBrowsers
        self.signatures = signatures
        self.personsSignatures = personsSignatures
    }

    /// Everything that either of two lists names. It is in use only while one takes the other's place
    /// (`FlowPipeline.change(to:agents:recognizing:)`).
    func union(_ other: BrowserList) -> BrowserList {
        var combined = BrowserList(
            places: places.union(other.places),
            defaultBrowsers: defaultBrowsers.union(other.defaultBrowsers),
            signatures: signatures.union(other.signatures),
            personsSignatures: PersonsSignatures(
                ofDefault: personsSignatures.ofDefault.union(other.personsSignatures.ofDefault),
                ofAdded: personsSignatures.ofAdded.union(other.personsSignatures.ofAdded)
            )
        )
        combined.canRecord = canRecord || other.canRecord
        return combined
    }

    /// Whether a signature on the list, whoever put it there, is as asked.
    func hasSignature(where isOne: (BrowserSignature) -> Bool) -> Bool {
        signatures.contains(where: isOne) || personsSignatures.ofDefault.contains(where: isOne)
            || personsSignatures.ofAdded.contains(where: isOne)
    }

    /// Whether an actor is in a listed place: an app or a program that is there or lies inside it. An agent, macOS and
    /// an actor that is not known never are, whatever program connects for them.
    ///
    /// It does not say that what connects for the actor is a browser's: that is asked of each program by its own
    /// signature (`clearsFarEnd(of:)`). Whether an agent's session is a browser's is another question again
    /// (`standing(of:)`).
    public func holds(_ actor: ActorKey) -> Bool {
        actor.path.map(places.hold) ?? false
    }

    /// Whether a program counts as unread though something was read of its signature: that says nothing for sure
    /// (`BrowserRule.saysWhose(_:)`), and the program is in a listed place, or its file is called like a listed program
    /// of macOS's. One that names who signs at the place is the browser's all the same, which is asked first.
    public func countsAsUnread(_ program: FlowProgram) -> Bool {
        guard let path = program.path.value, program.signing.isKnown, !BrowserRule.saysWhose(program.signing)
        else { return false }
        return places.hold(path.untrusted.utf8) || BrowserRule.couldBeListedOfMacOS(path, in: self)
    }

    /// Whether the far ends of a program's connections may be stored, by where the program is and who signed it. It
    /// speaks of connections outside any session, whose actor is known and is in no listed place. When in doubt they
    /// may not (`BrowserRule`).
    public func keepsFarEnds(
        ofProgramAt path: FlowFact<ObservedString>,
        signing: FlowFact<SigningIdentity>
    ) -> Bool {
        BrowserRule.decision(for: FlowProgram(path: path, signing: signing), of: nil, in: self).isKept
    }

    /// The same of a program that connected for an actor too. Where that is in a listed place, the browser there
    /// started the program, and the place covers it by its signature wherever it is.
    public func keepsFarEnds(of program: FlowProgram, startedBy actor: ActorKey) -> Bool {
        BrowserRule.decision(for: program, of: actor, in: self).isKept
    }

    /// Whether where a program's connections went may stay with those that are stored for an actor. Under the name of
    /// one in a listed place it may only where the program was read and is somebody else's.
    public func keepsFarEnds(of program: FlowProgram, storedFor actor: ActorKey) -> Bool {
        BrowserRule.decision(for: program, storedFor: actor, in: self).isKept
    }

    /// Whether the store has to refuse a connection that comes with its far end, as one that nobody may be told of: its
    /// actor or its program is in a listed place, and the place covers the program or may. The pipeline asks the same
    /// rule and hands over none.
    ///
    /// Of a session its row is asked (`SessionBrowserStanding`), and what is known by its signature alone, wherever it
    /// is, a clearing finds (`keepsFarEnds(ofProgramAt:signing:)`).
    public func refusesFarEnd(of attribution: FlowAttribution) -> Bool {
        guard attribution.rootProgram == nil else { return false }
        let isProgramInPlace = attribution.program.path.value.map { places.hold($0.untrusted.utf8) } ?? false
        return (holds(attribution.actor.key) || isProgramInPlace) && clearsFarEnd(of: attribution)
    }

    /// Whether a stored connection may be called a browser's: Sight knows that its actor is a program on the list. The
    /// actor of an agent's session is the agent, and never one. That a far end was not kept does not say so: a program
    /// that could not be told from a browser has none kept either, and neither has a web view, whose connections a
    /// listed program makes for an app that is no browser and goes elsewhere itself. Where nothing says for which app
    /// that program connects it is the actor itself, and no browser all the same (`BrowserEntry.Kind.webViews`).
    ///
    /// What could not be told in time of a program that connects for a listed app is that app's: once a program is
    /// known to be somebody else's, the app is not its actor any more (`FlowJoiner`).
    public func isKnownBrowser(_ attribution: FlowAttribution) -> Bool {
        let evidence = BrowserEvidence(attribution)
        return switch BrowserRule.decision(for: evidence, in: self) {
        case .browser:
            holds(evidence.actor)
                || (evidence.isActorsOwnProgram && BrowserRule.isBrowsersOwn(evidence.program, in: self))
        case .mayBeBrowser, .unreadInPlace:
            evidence.actor.kind == .appBundle && holds(evidence.actor)
        case .kept, .actorNotKnown, .rootNotKnown, .sessionMayBeLost:
            false
        }
    }

    /// Whether the listed program that connects for web pages made this connection outside a session. A file name
    /// alone can be reason enough to leave a place out, but cannot tell a page why it was left out.
    public func isWebView(_ attribution: FlowAttribution) -> Bool {
        guard attribution.rootProgram == nil, let signing = attribution.program.signing.value,
              signatures.contains(where: { $0.kind == .webViews && BrowserRule.names($0, signing) })
        else { return false }
        return BrowserRule.decision(for: BrowserEvidence(attribution), in: self) == .browser
    }

    /// Whether nobody may be told where a stored connection went, by what this list says of it today: it is a
    /// browser's, or may be one's. It is what the store clears (store.md §15.8), asked of one connection by itself. The
    /// store may have the place for a while yet: a connection is stored by what was known then, and the store looks
    /// for these when it starts, with each list and once a day.
    ///
    /// Of a session its program says it (`SessionBrowserStanding.clearsFarEnds`).
    public func clearsFarEnd(of attribution: FlowAttribution) -> Bool {
        guard let program = attribution.rootProgram else {
            return !keepsFarEnds(of: attribution.program, storedFor: attribution.actor.key)
        }
        return standing(of: program).clearsFarEnds
    }

    private static func bundle(_ path: ObservedString) -> [UInt8]? {
        let slash = UInt8(ascii: "/")
        var bytes = Array(path.untrusted.utf8)
        while bytes.last == slash {
            bytes.removeLast()
        }
        return path.isTruncated || bytes.first != slash ? nil : bytes
    }
}

extension BrowserList: RedactedPrinting {
    /// A fixed placeholder. The paths are never printed.
    public static let placeholder = "<browser list>"
}
