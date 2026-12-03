// SPDX-License-Identifier: Apache-2.0

/// The protocol a connection runs over.
public enum Transport: String, Sendable, Codable, Hashable, CaseIterable {
    /// TCP.
    case tcp
    /// UDP, which includes QUIC.
    case udp
    /// Anything else a provider reports as a connection.
    case other
}
