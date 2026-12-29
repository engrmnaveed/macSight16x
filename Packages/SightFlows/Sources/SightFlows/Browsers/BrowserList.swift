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
/// A path is observed text and is compared by its bytes, with no resolving of links and no folding: whoever makes the
/// list gives each path in the form a provider reports it. A browser that is not on the list is stored like any app
/// until the list is fixed (store.md §15.8).
public struct BrowserList: Sendable, Hashable {
    /// Where the bundles are, the default browser's among them, without a trailing slash. Untrusted.
    let bundles: Set<[UInt8]>

    /// Which of the bundles are the default browser's: each copy of it that is known.
    let defaultBrowsers: Set<[UInt8]>

    /// The signatures of Sight's own list.
    let signatures: Set<BrowserSignature>

    /// By what the default browser's own program is known wherever it is, and the same of the other apps that are on
    /// the list by the person's hand. They are kept from Sight's own: an agent of the registry is a browser by those
    /// alone (`standing(of:)`).
    let personsSignatures: PersonsSignatures

    /// The signatures of the person's own browsers.
    struct PersonsSignatures: Sendable, Hashable {
        var ofDefault: Set<BrowserSignature> = []
        var ofAdded: Set<BrowserSignature> = []
    }

    /// Makes the list to use with a registry, from the apps as they were found, one for each place that a copy of an
    /// app has:
    ///
    /// - `own`: the browsers of Sight's own list, found with their listed signatures;
    /// - `defaultBrowser`: the person's, or none when macOS named none;
    /// - `added`: the other apps on the list by the person's hand, an earlier default browser among them
    ///   (`../decisions.md` #185);
    /// - `pair`: gives the signatures of Sight's own list, and was asked whether an agent and a browser are one program
    ///   (`AgentsAndBrowsers`).
    public init(
        own: some Sequence<BrowserApp>,
        defaultBrowser: some Collection<BrowserApp>,
        added: some Collection<BrowserApp>,
        signaturesOf pair: AgentsAndBrowsers
    ) {
        let defaultBrowsers = Set(defaultBrowser.compactMap { Self.bundle($0.place) })
        let others = own.compactMap { Self.bundle($0.place) } + added.compactMap { Self.bundle($0.place) }
        self.init(
            bundles: defaultBrowsers.union(others),
            defaultBrowsers: defaultBrowsers,
            signatures: Set(pair.browsers),
            personsSignatures: PersonsSignatures(
                ofDefault: Set(defaultBrowser.compactMap(\.signature)), ofAdded: Set(added.compactMap(\.signature))
            )
        )
    }

    /// Makes a list. A path that cannot name a bundle is left out: a relative one, `/` itself, or one that was cut.
    ///
    /// Only for tests: signatures given here were asked about by nobody.
    init(
        defaultBrowser: ObservedString? = nil,
        bundlePaths: some Sequence<ObservedString>,
        signatures: some Sequence<BrowserSignature>,
        personsSignatures: PersonsSignatures = PersonsSignatures()
    ) {
        let defaultBrowsers = Set([defaultBrowser].compactMap { $0.flatMap(Self.bundle) })
        self.init(
            bundles: defaultBrowsers.union(bundlePaths.compactMap(Self.bundle)),
            defaultBrowsers: defaultBrowsers,
            signatures: Set(signatures),
            personsSignatures: personsSignatures
        )
    }

    private init(
        bundles: Set<[UInt8]>,
        defaultBrowsers: Set<[UInt8]>,
        signatures: Set<BrowserSignature>,
        personsSignatures: PersonsSignatures
    ) {
        self.bundles = bundles
        self.defaultBrowsers = defaultBrowsers
        self.signatures = signatures
        self.personsSignatures = personsSignatures
    }

    /// Everything that either of two lists names. It is in use only while one takes the other's place
    /// (`FlowPipeline.change(to:agents:recognizing:)`).
    func union(_ other: BrowserList) -> BrowserList {
        BrowserList(
            bundles: bundles.union(other.bundles),
            defaultBrowsers: defaultBrowsers.union(other.defaultBrowsers),
            signatures: signatures.union(other.signatures),
            personsSignatures: PersonsSignatures(
                ofDefault: personsSignatures.ofDefault.union(other.personsSignatures.ofDefault),
                ofAdded: personsSignatures.ofAdded.union(other.personsSignatures.ofAdded)
            )
        )
    }

    /// Whether a signature on the list, whoever put it there, is as asked.
    func hasSignature(where isOne: (BrowserSignature) -> Bool) -> Bool {
        signatures.contains(where: isOne) || personsSignatures.ofDefault.contains(where: isOne)
            || personsSignatures.ofAdded.contains(where: isOne)
    }

    /// Whether an actor is a listed browser: an app or a program that is one of the bundles or lies inside one. An
    /// agent, macOS and an actor that is not known never are, whatever program connects for them. Whether an agent's
    /// session is a browser's is another question, which its actor cannot answer (`standing(of:)`).
    public func holds(_ actor: ActorKey) -> Bool {
        switch actor.kind {
        case .appBundle, .programPath: holds(actor.payload)
        case .registryAgent, .system, .notKnown: false
        }
    }

    /// Whether the far ends of a program's connections may be stored, by where the program is and who signed it. It
    /// speaks of connections outside any session, whose actor is known and is no listed browser. When in doubt they may
    /// not (`BrowserRule`).
    public func keepsFarEnds(
        ofProgramAt path: FlowFact<ObservedString>,
        signing: FlowFact<SigningIdentity>
    ) -> Bool {
        BrowserRule.decision(forProgramAt: path, signing: signing, in: self).isKept
    }

    /// Whether a stored connection may be called a browser's: Sight knows that its actor is a program on the list. The
    /// actor of an agent's session is the agent, and never one. That a far end was not kept does not say so: a program
    /// that could not be told from a browser has none kept either, and neither has a web view, whose connections a
    /// listed program makes for an app that is no browser and goes elsewhere itself. Where nothing says for which app
    /// that program connects it is the actor itself, and no browser all the same (`BrowserEntry.Kind.webViews`).
    public func isKnownBrowser(_ attribution: FlowAttribution) -> Bool {
        let evidence = BrowserEvidence(attribution)
        guard BrowserRule.decision(for: evidence, in: self) == .browser else { return false }
        return holds(evidence.actor)
            || (evidence.isActorsOwnProgram && BrowserRule.isBrowsersOwn(evidence.path, evidence.signing, in: self))
    }

    /// Whether nobody may be told where a stored connection went, by what this list says of it today: it is a
    /// browser's, or may be one's. It is what the store clears (store.md §15.8), asked of one connection by itself. The
    /// store may have the place for a while yet: a connection is stored by what was known then, and the store looks
    /// for these when it starts, with each list and once a day.
    ///
    /// Of a session its program says it (`SessionBrowserStanding.clearsFarEnds`).
    public func clearsFarEnd(of attribution: FlowAttribution) -> Bool {
        let evidence = BrowserEvidence(attribution)
        guard let program = evidence.rootProgram else {
            return holds(evidence.actor) || !keepsFarEnds(ofProgramAt: evidence.path, signing: evidence.signing)
        }
        return standing(of: program).clearsFarEnds
    }

    /// Whether a path is one of the bundles or lies inside one.
    func holds(_ path: some Collection<UInt8>) -> Bool {
        Self.lies(path, in: bundles)
    }

    /// Whether a path is one of some paths or lies inside one, cut only at a slash.
    static func lies(_ path: some Collection<UInt8>, in places: Set<[UInt8]>) -> Bool {
        guard !places.isEmpty else { return false }
        let bytes = Array(path)
        if places.contains(bytes) {
            return true
        }
        return bytes.indices.contains { bytes[$0] == slash && places.contains(Array(bytes[..<$0])) }
    }

    private static let slash = UInt8(ascii: "/")

    private static func bundle(_ path: ObservedString) -> [UInt8]? {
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
