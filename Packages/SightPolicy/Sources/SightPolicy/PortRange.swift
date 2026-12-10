// SPDX-License-Identifier: Apache-2.0

/// The remote ports an entry covers, from `lowest` to `highest` inclusive. An entry with no range covers any port.
public struct PortRange: Sendable, Hashable, Codable {
    /// The first port covered.
    public let lowest: UInt16

    /// The last port covered.
    public let highest: UInt16

    /// Makes a range, refusing one whose lowest port is above its highest.
    public init(_ lowest: UInt16, _ highest: UInt16) throws(ModelRefusal) {
        guard lowest <= highest else { throw .portsOutOfOrder }
        self.lowest = lowest
        self.highest = highest
    }

    /// The range of one port.
    public init(_ port: UInt16) {
        lowest = port
        highest = port
    }

    /// Whether the range covers a port.
    public func contains(_ port: UInt16) -> Bool {
        lowest <= port && port <= highest
    }

    private enum CodingKeys: String, CodingKey {
        case lowest
        case highest
    }

    /// Decodes a range, refusing one whose lowest port is above its highest.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            container.decode(UInt16.self, forKey: .lowest),
            container.decode(UInt16.self, forKey: .highest)
        )
    }
}
