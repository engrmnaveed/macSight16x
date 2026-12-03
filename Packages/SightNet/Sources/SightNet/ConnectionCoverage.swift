// SPDX-License-Identifier: Apache-2.0

import SightCore

/// How well a provider knows each kind of fact about a connection.
///
/// One field per fact, so a provider cannot leave a fact out and no reader has to fall back on a default.
public struct ConnectionCoverage: Sendable, Codable, Hashable {
    /// That a connection happened at all.
    public var existence: Coverage

    /// Which process opened or accepted it.
    public var process: Coverage

    /// The address and port of the other end.
    public var remoteAddress: Coverage

    /// The name of the other end.
    public var hostName: Coverage

    /// How much it carried.
    public var bytes: Coverage

    /// When it started and when it ended.
    public var startAndEnd: Coverage

    /// Which side opened it.
    public var direction: Coverage

    /// Makes a table from the coverage of every fact.
    public init(
        existence: Coverage,
        process: Coverage,
        remoteAddress: Coverage,
        hostName: Coverage,
        bytes: Coverage,
        startAndEnd: Coverage,
        direction: Coverage
    ) {
        self.existence = existence
        self.process = process
        self.remoteAddress = remoteAddress
        self.hostName = hostName
        self.bytes = bytes
        self.startAndEnd = startAndEnd
        self.direction = direction
    }

    /// The coverage of one fact.
    public subscript(fact: ConnectionFact) -> Coverage {
        switch fact {
        case .existence: existence
        case .process: process
        case .remoteAddress: remoteAddress
        case .hostName: hostName
        case .bytes: bytes
        case .startAndEnd: startAndEnd
        case .direction: direction
        }
    }
}
