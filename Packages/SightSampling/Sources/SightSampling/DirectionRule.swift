// SPDX-License-Identifier: Apache-2.0

import SightNet

/// How the sampling provider infers which side opened a connection, since a socket record does not say.
///
/// Inbound when the same process has a listener with the same transport on the connection's local port that serves
/// the connection's local address: a listener on that very address, or on the wildcard address of its family, or, for
/// an IPv4 address, a wildcard IPv6 listener that the system says speaks IPv4 too (a dual-stack listener, the default
/// for many servers); one that says IPv6 only does not serve IPv4. Outbound otherwise. A provider infers it once, when
/// it first sees the connection, and never changes it.
///
/// What the rule cannot tell, so reads as outbound: a connection accepted through another process's listener (a
/// descriptor passed on, a socket the system's launcher handed over), a connection whose listener was closed before
/// the look that first saw it, and a UDP "server", which has no listener.
public enum DirectionRule {
    /// The direction of a connection with this transport and local end, from the sockets its process listens on.
    public static func direction(
        transport: Transport,
        local: Endpoint,
        listeners: some Sequence<SocketReading>
    ) -> Direction {
        let accepted = listeners.contains { listener in
            listener.state == .listening
                && listener.transport == transport
                && listener.local.port == local.port
                && listener.serves(local.address)
        }
        return accepted ? .inbound : .outbound
    }
}

extension SocketReading {
    /// Whether a listener on this socket's address accepts connections to `address`: its own address, any address of
    /// its family when it listens on the wildcard, and any IPv4 address too when it is a dual-stack IPv6 wildcard.
    func serves(_ address: InternetAddress) -> Bool {
        if local.address == address {
            return true
        }
        guard local.address.isWildcard else { return false }
        return local.address.family == address.family
            || isDualStack && local.address.family == .ipv6 && address.family == .ipv4
    }
}

extension InternetAddress {
    /// Whether this is the address that stands for every address of its family: all zeros.
    var isWildcard: Bool {
        octets.allSatisfy { $0 == 0 }
    }
}
