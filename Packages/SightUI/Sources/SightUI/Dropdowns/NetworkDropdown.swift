// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Everything the network dropdown draws (A7c): the rates received and sent now and over the span, whether the Mac is
/// offline, and the Mac's own address on each network port.
///
/// It draws nothing it has no source for: no totals for today, no name for the network, no "connected through", no
/// public address and no bytes per app (rulings on A7c, `docs/engineering/views.md` §6.6). "Now" is given, never read
/// from a clock here.
public struct NetworkDropdown: Sendable, Codable, Hashable {
    /// A network interface as the private address needs it: whether it is a port, whether it is up, its addresses.
    ///
    /// The addresses are the Mac's own, private data: they are observed text, shown only through `displayText` and
    /// never interpolated, and printing a port gives a placeholder in their place. A port's addresses are put in the
    /// order of their text, as the sampler's facts keep them, so which is first never depends on the order a feed
    /// gave them in; an address with nothing readable in it is no address, and one that comes twice is one. Decoding
    /// applies the same rules.
    public struct Port: Sendable, Codable, Hashable {
        /// Whether this is a Wi-Fi, wired or cellular port, as the totals count them, and not a loopback, a tunnel, a
        /// bridge or another interface of the system's own. Unknown until the system has said what the interface is.
        public let isCounted: Observed<Bool>
        /// Whether the interface is up.
        public let isUp: Bool
        /// Its IPv4 addresses, in the order of their text.
        public let ipv4Addresses: [ObservedString]
        /// Its IPv6 addresses, in the order of their text.
        public let ipv6Addresses: [ObservedString]

        /// Makes a port, with each family's addresses in the order of their text, leaving out an address with nothing
        /// readable in it and a repeat of one.
        public init(
            isCounted: Observed<Bool>,
            isUp: Bool,
            ipv4Addresses: [ObservedString],
            ipv6Addresses: [ObservedString]
        ) {
            self.isCounted = isCounted
            self.isUp = isUp
            self.ipv4Addresses = Self.readable(ipv4Addresses)
            self.ipv6Addresses = Self.readable(ipv6Addresses)
        }

        /// The addresses that have something to show, each once, in the order of their text.
        private static func readable(_ addresses: [ObservedString]) -> [ObservedString] {
            var seen = Set<String>()
            return addresses.sorted { $0.untrusted < $1.untrusted }.filter { address in
                guard let shown = address.displayText else { return false }
                return seen.insert(shown).inserted
            }
        }

        /// The address the row shows for this port: its first IPv4 address, or, with none, its first IPv6 address.
        fileprivate var shownAddress: String? {
            (ipv4Addresses.first ?? ipv6Addresses.first)?.displayText
        }
    }

    /// What the private address row says, from the facts (ruling 3 on A7c).
    enum PrivateAddress: Hashable {
        /// The facts have not been read yet, or an interface that may be a port has not been identified yet: the
        /// not-read-yet look. Unknown is never "None".
        case notReadYet
        /// The source cannot read the facts on this Mac.
        case unavailable
        /// The facts were read and hold no address for a port that is up.
        case none
        /// The addresses to show, one for each port that is up, in the order of the ports.
        case shown([String])
    }

    /// Bytes received per second: the header's first rate and the chart's first line.
    public let received: VitalMetric
    /// Bytes sent per second: the header's second rate and the chart's second line.
    public let sent: VitalMetric
    /// Whether the Mac is not connected. True only while the network path reads not connected; a path that is
    /// connected or needs a connection, and one with no current reading, claim nothing.
    public let isOffline: Bool
    /// The Mac's network interfaces, or why they are not known.
    public let ports: Observed<[Port]>
    /// The moment the dropdown shows.
    public let now: Date
    /// How much history the chart shows.
    public let span: DropdownSpan

    /// Makes the dropdown's content.
    public init(
        received: VitalMetric,
        sent: VitalMetric,
        isOffline: Bool,
        ports: Observed<[Port]>,
        now: Date,
        span: DropdownSpan = .lastHour
    ) {
        self.received = received
        self.sent = sent
        self.isOffline = isOffline
        self.ports = ports
        self.now = now
        self.span = span
    }

    /// The chart's window: the span that ends now.
    public var window: DateInterval {
        span.window(endingAt: now)
    }

    /// The header's second line: "Offline" while the Mac is not connected, and otherwise none. No network name and no
    /// "Connected through": no documented source gives them yet.
    func detail() -> DropdownDetail? {
        isOffline ? DropdownDetail(NetworkDropdownText.offline) : nil
    }

    /// The two rates as the header draws and reads them. A rate is written exactly, never in the tiles' compact form.
    func rates(_ formatter: SightFormatter) -> DropdownRates {
        let scale = SparklineScale.shared(by: [received, sent], in: window)
        return DropdownRates(
            received: VitalReadout(metric: received, window: window, scale: scale, formatter: formatter),
            sent: VitalReadout(metric: sent, window: window, scale: scale, formatter: formatter)
        )
    }

    /// The private address: for each port that counts and is up, its IPv4 address, or, where it has only an IPv6
    /// address, that address. "None" only when the facts were read and hold no such address; unknown is never "None".
    var privateAddress: PrivateAddress {
        switch ports {
        case .unknown(.notReported):
            return .notReadYet
        case .unknown(.notCovered):
            return .unavailable
        case let .known(ports):
            var shown: [String] = []
            var undecided = false
            for port in ports where port.isUp {
                guard let address = port.shownAddress else { continue }
                switch port.isCounted {
                case .known(true) where !shown.contains(address): shown.append(address)
                case .known: break
                case .unknown: undecided = true
                }
            }
            if !shown.isEmpty {
                return .shown(shown)
            }
            return undecided ? .notReadYet : .none
        }
    }
}

public extension NetworkDropdown {
    private enum CodingKeys: String, CodingKey {
        case received
        case sent
        case isOffline
        case ports
        case now
        case span
    }

    /// Decodes the content through the initializer, so its rules hold for what is decoded too.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            received: container.decode(VitalMetric.self, forKey: .received),
            sent: container.decode(VitalMetric.self, forKey: .sent),
            isOffline: container.decode(Bool.self, forKey: .isOffline),
            ports: container.decode(Observed<[Port]>.self, forKey: .ports),
            now: container.decode(Date.self, forKey: .now),
            span: container.decode(DropdownSpan.self, forKey: .span)
        )
    }

    /// Encodes the content.
    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(received, forKey: .received)
        try container.encode(sent, forKey: .sent)
        try container.encode(isOffline, forKey: .isOffline)
        try container.encode(ports, forKey: .ports)
        try container.encode(now, forKey: .now)
        try container.encode(span, forKey: .span)
    }
}

public extension NetworkDropdown.Port {
    private enum CodingKeys: String, CodingKey {
        case isCounted
        case isUp
        case ipv4Addresses
        case ipv6Addresses
    }

    /// Decodes a port through the initializer, so an address with nothing readable in it, or one that comes twice, is
    /// left out of what is decoded as it is of what is made.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            isCounted: container.decode(Observed<Bool>.self, forKey: .isCounted),
            isUp: container.decode(Bool.self, forKey: .isUp),
            ipv4Addresses: container.decode([ObservedString].self, forKey: .ipv4Addresses),
            ipv6Addresses: container.decode([ObservedString].self, forKey: .ipv6Addresses)
        )
    }

    /// Encodes the port.
    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(isCounted, forKey: .isCounted)
        try container.encode(isUp, forKey: .isUp)
        try container.encode(ipv4Addresses, forKey: .ipv4Addresses)
        try container.encode(ipv6Addresses, forKey: .ipv6Addresses)
    }
}

/// What the row says holds the Mac's own addresses, which are private data: printing or dumping it gives the case with
/// each address as a placeholder, never the address, as `NetworkAddress` and `ObservedString` print.
extension NetworkDropdown.PrivateAddress: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// The case, and a placeholder for each address.
    var description: String {
        switch self {
        case .notReadYet: "notReadYet"
        case .unavailable: "unavailable"
        case .none: "none"
        case let .shown(addresses): "shown(" + addresses.map { _ in "<address>" }.joined(separator: ", ") + ")"
        }
    }

    /// The case, and a placeholder for each address.
    var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping what the row says does not print an address.
    var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
