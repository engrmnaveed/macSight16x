// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet
import SightPolicy

/// Which place an entry of the ledger is for, and whose account reached it: what two connections share to be in one
/// entry, and what a view asks for one entry by.
///
/// It is made of identifiers alone: no display name is part of it, and neither is a name a program only claimed, which
/// never says where a connection went (policy-engine §3.1). The account is part of it, so another account's
/// connections are never counted with the person's (`../decisions.md` #62 a). Every connection whose destination is not
/// kept has a place that stands for all like it, since nothing says whether they went to one place or several
/// (`../decisions.md` #98): one for those of the programs Sight knows to be browsers and of the sessions it treats as
/// one, one for the program that connects for web pages, and one for the rest.
public struct LedgerPlace: Sendable, Hashable {
    /// The place itself.
    public enum Site: Sendable, Hashable {
        /// A service the knowledge base recognizes.
        case service(ServiceKey)
        /// A host the knowledge base does not recognize, named by something tied to the address.
        case host(HostName)
        /// An address with no name tied to it. An IPv4-mapped IPv6 address is the IPv4 address it carries, as the
        /// policy reads it. Why it has no name is not part of the place: one address is one place.
        case address(InternetAddress)
        /// A port of this Mac.
        case thisMac(port: UInt16)
        /// This Mac, at a port that is not known.
        case thisMacPortNotKnown
        /// Every destination that is not kept because a browser connected there (`Destination.ofBrowser`), or a session
        /// that Sight treats as one (`Destination.ofBrowsersSession`).
        case browsers
        /// The system program that connects for web pages, including those in apps that are no browser.
        case webView
        /// Every other destination that is not kept. So it never says that a program is a browser, and every one of
        /// another account's that is not kept is here, since nothing is to be said of its programs.
        case notKept
    }

    /// Where the connections went.
    public let site: Site

    /// Whose account made them.
    public let account: Subject.Account

    /// The place a destination is, for a connection of an account's.
    public init(_ destination: Destination, account: Subject.Account) {
        site = switch destination.naming {
        case let .service(key, _, _): .service(key)
        case let .host(bound): .host(bound.host)
        case let .address(address, _): .address(address.ipv4MappedAsIPv4)
        case let .thisMac(_, .known(port)): .thisMac(port: port)
        case .thisMac(_, .unknown): .thisMacPortNotKnown
        case .notKept where account == .person && destination.isOfBrowser: .browsers
        case .notKept where account == .person && destination == .ofWebView: .webView
        case .notKept: .notKept
        }
        self.account = account
    }

    /// Whether it stands for destinations that are not kept, of which an entry holds no host, address or port.
    var isNotKept: Bool {
        site == .browsers || site == .webView || site == .notKept
    }

    /// Whether it is a port of this Mac, known or not.
    var isThisMac: Bool {
        switch site {
        case .thisMac, .thisMacPortNotKnown: true
        case .service, .host, .address, .browsers, .webView, .notKept: false
        }
    }
}

extension LedgerPlace {
    /// Bytes that order places the same way every time: the account, the kind of place, then its identifier's bytes.
    ///
    /// They order entries first seen at one moment, and decide which places of a kind a day lists past the most it may
    /// (`LedgerPlaceKind`). So services come before named hosts, and those before bare addresses: a scan of addresses
    /// never takes the place of a service or a host. A program that reaches thousands of named hosts can take that of
    /// other hosts and of addresses, which are then counted with the rest.
    var orderBytes: [UInt8] {
        let person: UInt8 = account == .person ? 0 : 1
        return switch site {
        case .browsers: [person, 0, 0]
        case .notKept: [person, 0, 1]
        case .webView: [person, 0, 2]
        case let .service(key): [person, 1] + Array(key.rawValue.utf8)
        case let .host(host): [person, 2] + host.untrustedBytes
        case let .address(address): [person, 3] + address.orderBytes
        case .thisMacPortNotKnown: [person, 4]
        case let .thisMac(port): [person, 5, UInt8(port >> 8), UInt8(port & 0xFF)]
        }
    }
}

extension LedgerOrder {
    /// The order of a place.
    init(_ place: LedgerPlace) {
        self.init(bytes: place.orderBytes)
    }
}

extension InternetAddress {
    /// Bytes that order addresses the same way every time: IPv4 before IPv6, each by its own bytes.
    var orderBytes: [UInt8] {
        [family == .ipv4 ? 4 : 6] + octets
    }
}

extension LedgerPlace: PlaceholderPrinting {
    /// A fixed placeholder. The host and the address are never printed.
    public static let placeholder = "<ledger place>"
}

extension LedgerPlace.Site: PlaceholderPrinting {
    /// A fixed placeholder. The host and the address are never printed.
    public static let placeholder = "<ledger site>"
}
