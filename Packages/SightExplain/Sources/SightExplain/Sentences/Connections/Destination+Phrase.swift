// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

extension Destination {
    /// Where a connection went, as a sentence at 1× or 16× names it: the copy guide's one naming rule (§2; the lead's
    /// ruling L1 on M2-10).
    ///
    /// - A recognized service reads as the service ("GitHub").
    /// - An unrecognized host with a name tied to its address reads as the host ("files.drop.example"), cut from
    ///   the left when long, never inside its registrable domain. A host that is not a name a person could tell an
    ///   owner by (one label, or a public suffix itself) would stand bare where a service name goes, so it reads as
    ///   §2 says an unrecognized destination does: "an address Sight doesn't recognize (anthropic)".
    /// - An address of a local network with no name reads as what the address alone says, whether names are covered or
    ///   not: "an address on a local network (169.254.7.12)" for a link-local one, "an address on a private network
    ///   (192.168.1.20)" for a private one (proposals; destinations.md §4).
    /// - Any other address with no name reads "an address Sight doesn't recognize (203.0.113.42)". Where names are not
    ///   covered at all it reads as itself, "198.51.100.10" (the lead's ruling N3 on M2-14): there every address is
    ///   without one, so to say so of each tells nothing about it, and nothing says that a name is still to come.
    /// - An address of this Mac reads "Postgres on this Mac", or "a program on this Mac" (a proposal); its port starts
    ///   at 4× and is the row's to show.
    /// - One that is not kept reads "an address", and only where the words cannot stand without a destination
    ///   (`ConnectionWording.notKeptBody(_:actor:)`).
    ///
    /// A name only the program gave (`claim`) is never where a connection went, in any class of line (ruling L7): the
    /// type keeps it out of `naming`, so nothing here can read it.
    func sentencePhrase(_ context: SentenceContext) -> String {
        switch naming {
        case let .service(_, name, _):
            SentenceName(service: name).destinationPhrase()
        case let .host(bound):
            Self.hostPhrase(bound.host, context)
        case let .address(address, _) where address.addressClass == .thisMacOnly:
            Self.thisMacPhrase(nil)
        case let .address(address, _) where address.localNetwork == .linkLocal:
            ConnectionPhrase.addressOnLocalNetwork.text(address.sentenceText)
        case let .address(address, _) where address.localNetwork == .privateUse:
            ConnectionPhrase.addressOnPrivateNetwork.text(address.sentenceText)
        case let .address(address, .notReported):
            ConnectionPhrase.addressNotRecognized.text(address.sentenceText)
        case let .address(address, .notCovered):
            address.sentenceText
        case let .thisMac(name, _):
            Self.thisMacPhrase(name)
        case .notKept:
            ConnectionPhrase.anAddress.text()
        }
    }

    /// Where a connection went, in a row's phrase at 4×: as at 1×, except that an address, and a host that is not a
    /// name a person could tell an owner by, read "an address", which the row's Destination column shows (B4), and
    /// where that column says "Not kept".
    func rowPhrase(_ context: SentenceContext) -> String {
        switch naming {
        case let .service(_, name, _):
            SentenceName(service: name).destinationPhrase()
        case let .host(bound) where Self.ownsAName(bound.host, context):
            Self.hostPhrase(bound.host, context)
        case .host, .address, .notKept:
            ConnectionPhrase.anAddress.text()
        case let .thisMac(name, _):
            Self.thisMacPhrase(name)
        }
    }

    /// Whether the destination is a service the knowledge base recognizes, whose name a list of services may hold.
    var isRecognizedService: Bool {
        if case .service = naming {
            true
        } else {
            false
        }
    }

    /// The claim a sentence at 16× may show, as a claim: only for an address with no name tied to it, where it is the
    /// one name the connection gave.
    func claimSentence(_ context: SentenceContext) -> String? {
        guard case .address = naming, let claim else { return nil }
        let named = SentenceName(host: claim.host, suffixes: context.suffixes)
        let host = named.placed(.claim, bracketed: false) ?? PhraseKey.serviceWithNoReadableName.text()
        return claim.mayBeCover ? ClaimKey.claimMayBeCover.text(host) : ClaimKey.claim.text(host)
    }

    private static func hostPhrase(_ host: HostName, _ context: SentenceContext) -> String {
        let named = SentenceName(host: host, suffixes: context.suffixes)
        guard ownsAName(host, context) else {
            return ConnectionPhrase.addressNotRecognized.text(named.destinationPhrase(bracketed: true))
        }
        return named.destinationPhrase()
    }

    /// Whether a host is a name a person could tell an owner by: it has a registrable domain, or, when the suffix list
    /// was not read, it has more than one label.
    static func ownsAName(_ host: HostName, _ context: SentenceContext) -> Bool {
        switch context.suffixes.registrableDomain(of: host, in: .icannAndPrivate) {
        case .domain: true
        case .none: false
        case .notKnown: host.labelCount > 1
        }
    }

    private static func thisMacPhrase(_ name: ServiceName?) -> String {
        guard let name else { return ConnectionPhrase.programOnThisMac.text() }
        let named = SentenceName(service: name)
        guard named.isReadable else { return ConnectionPhrase.programOnThisMac.text() }
        return ConnectionPhrase.onThisMac.text(named.destinationPhrase())
    }
}
