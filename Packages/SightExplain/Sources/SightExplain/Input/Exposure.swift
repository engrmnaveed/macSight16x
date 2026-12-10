// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A program listens for connections (copy guide §2, "Listening on all interfaces" and "Listening on loopback"; §3,
/// Exposure): who, how far it can be reached from, and on which port.
///
/// Both facts are `Observed`: a listener whose address cannot be read has no known reach, and is never read as
/// loopback only. It is not `Codable`: it is made again from the exposure records of M2-18.
public struct Exposure: Sendable, Equatable {
    /// How far a listener can be reached from.
    public enum Reach: Sendable, Hashable, CaseIterable {
        /// Only this Mac: it listens on loopback.
        case thisMacOnly
        /// Any device on the person's network: it listens on all interfaces.
        case anyDeviceOnYourNetwork
    }

    /// The program that listens.
    public let subject: Subject

    /// How far it can be reached from.
    public let reach: Observed<Reach>

    /// The port it listens on.
    public let port: Observed<UInt16>

    /// Makes an exposure.
    public init(subject: Subject, reach: Observed<Reach>, port: Observed<UInt16>) {
        self.subject = subject
        self.reach = reach
        self.port = port
    }
}

extension Exposure: PlaceholderPrinting {
    /// A fixed placeholder. The name is never printed.
    public static let placeholder = "<exposure>"
}
