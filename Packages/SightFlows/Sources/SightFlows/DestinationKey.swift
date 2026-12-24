// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// Where a connection went, as evidence: one kind byte and a payload. It never depends on a data file, so it never
/// changes; naming it (a service, a host, "an address Sight doesn't recognize") is done when it is read.
public struct DestinationKey: Sendable, Hashable {
    /// What the key is made of, and its first byte.
    public enum Kind: UInt8, Sendable, Hashable, CaseIterable {
        /// An address: 4 or 16 bytes.
        case address = 0x01
        /// This Mac, by a port: 2 bytes.
        case thisMac = 0x02
        /// A host name bound to the connection (a later tier): its bytes.
        case boundHost = 0x03
        /// Sight had the far end and chose not to store it: no payload.
        case notKept = 0x04
    }

    /// What the key is made of.
    public let kind: Kind

    /// The bytes after the kind byte. Untrusted where they are an address or a host.
    public let payload: [UInt8]

    private init(kind: Kind, payload: [UInt8]) {
        self.kind = kind
        self.payload = payload
    }

    /// The key as the store keeps it: the kind byte, then the payload.
    public var bytes: [UInt8] {
        [kind.rawValue] + payload
    }

    /// The key of an address, an IPv4-mapped one read as the IPv4 address it carries (`ipv4MappedAsIPv4`, the one
    /// reading the address classes and the policy share), so one destination has one key.
    public static func address(_ address: InternetAddress) -> DestinationKey {
        DestinationKey(kind: .address, payload: address.ipv4MappedAsIPv4.octets)
    }

    /// The key of this Mac, by a port.
    public static func thisMac(port: UInt16) -> DestinationKey {
        DestinationKey(kind: .thisMac, payload: [UInt8(port >> 8), UInt8(port & 0xFF)])
    }

    /// The key of a host name bound to the connection.
    public static func boundHost(_ host: HostName) -> DestinationKey {
        DestinationKey(kind: .boundHost, payload: host.untrustedBytes)
    }

    /// The key of a far end Sight had and chose not to store, as for a browser's connections (the owner's ruling on
    /// M2-07, "live only"). All such connections share it, so it says nothing of where any went.
    public static let notKept = DestinationKey(kind: .notKept, payload: [])

    /// Reads a stored key, or refuses one whose first byte is no kind, whose payload does not fit its kind, or whose
    /// form the rules here never write (an IPv4-mapped address, a host not in the one rule's form).
    public init(bytes: [UInt8]) throws(FlowValueRefusal) {
        guard let first = bytes.first, let kind = Kind(rawValue: first) else { throw .malformedKey }
        let payload = Array(bytes.dropFirst())
        let made: DestinationKey? = switch kind {
        case .address: InternetAddress(octets: payload).map(Self.address)
        case .thisMac: payload.count == 2 ? .thisMac(port: UInt16(payload[0]) << 8 | UInt16(payload[1])) : nil
        case .boundHost: HostName(observedBytes: payload.span).map(Self.boundHost)
        case .notKept: payload.isEmpty ? .notKept : nil
        }
        guard let made, made.payload == payload else { throw .malformedKey }
        self = made
    }

    /// The key of a connection's far end, by the address classes (destinations.md §4):
    ///
    /// - a far end not known has no key, for the same reason, and one Sight did not keep has the not-kept key;
    /// - a far end that is this Mac for the direction (`AddressClass.isThisMac(asFarEndOf:)`: loopback either way,
    ///   the unspecified addresses as an outbound connection's far end) is this Mac, by the port that was connected
    ///   to: the far end's for an outbound connection, this Mac's own for an inbound one, so that the two sides of a
    ///   loopback connection share one key. Inbound with this Mac's own end not known, it has no key, for that end's
    ///   reason;
    /// - any other far end, and any far end whose direction is not known, is its address.
    ///
    /// What follows from it: the key holds a port and no transport or family, so TCP and UDP on one port share a key,
    /// and so do the two loopback families (127.0.0.1 and ::1).
    ///
    /// And it is only as right as the direction. The sampling provider infers it, and its rule (`DirectionRule`,
    /// architecture §16.9) reads a server's side of a loopback connection as outbound in three cases: a connection
    /// accepted through another process's listener (a descriptor passed on, a socket the system's launcher handed
    /// over), one whose listener closed before the look that first saw it, and a UDP "server", which has no listener.
    /// The far end's port is then the client's, which macOS picked for that one connection, and each would be a place
    /// of its own. So where the direction is inferred, a far port that macOS gives out by itself (`firstPassingPort`)
    /// is not the key's when this Mac's own port is none: the port that both sides know the server by is. Where both
    /// are such ports, or a person has macOS begin with lower ones, a server's side still goes by the client's port.
    public static func farEnd(
        remote: FlowFact<Endpoint>,
        local: FlowFact<Endpoint>,
        direction: FlowFact<Direction>,
        directionIsInferred: Bool
    ) -> FlowFact<DestinationKey> {
        let far: Endpoint
        switch remote {
        case let .known(endpoint): far = endpoint
        case .unknown(.notKept): return .known(.notKept)
        case let .unknown(code): return .unknown(code)
        }
        guard case let .known(way) = direction, far.address.addressClass.isThisMac(asFarEndOf: way) else {
            return .known(.address(far.address))
        }
        switch way {
        case .outbound:
            guard directionIsInferred, far.port >= firstPassingPort, case let .known(near) = local,
                  (1 ..< firstPassingPort).contains(near.port)
            else { return .known(.thisMac(port: far.port)) }
            return .known(.thisMac(port: near.port))
        case .inbound:
            return local.map { .thisMac(port: $0.port) }
        }
    }

    /// The first of the ports that macOS gives a connection for which the program asked for none, as macOS sets it
    /// (`net.inet.ip.portrange.first`, read on macOS 27.2).
    static let firstPassingPort: UInt16 = 49152
}

extension DestinationKey: RedactedPrinting {
    /// A fixed placeholder. The address, port or host is never printed.
    public static let placeholder = "<destination key>"
}
