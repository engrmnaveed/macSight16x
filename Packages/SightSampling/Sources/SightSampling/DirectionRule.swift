// SPDX-License-Identifier: Apache-2.0

import SightNet

/// How the sampling provider infers which side opened a connection, since a socket record does not say.
///
/// Inbound when the same process listens with the same transport on the connection's local port, on the
/// connection's local address or on the wildcard address of its family; outbound otherwise. A provider infers it once,
/// when it first sees the connection, and never changes it.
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
                && listener.local.address.family == local.address.family
                && (listener.local.address == local.address || listener.local.address.isWildcard)
        }
        return accepted ? .inbound : .outbound
    }
}

extension InternetAddress {
    /// Whether this is the address that stands for every address of its family: all zeros.
    var isWildcard: Bool {
        octets.allSatisfy { $0 == 0 }
    }
}
