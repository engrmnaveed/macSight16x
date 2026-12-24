// SPDX-License-Identifier: Apache-2.0

/// How far each row of the meter is lit, from 0 to 4, whether the meter shows the row or not (A1, E2).
public struct MeterLevels: Sendable, Hashable {
    private let cpu: Int
    private let memory: Int
    private let network: Int
    private let agents: Int

    /// Makes the levels. One outside 0 to 4 is taken to the nearest end.
    public init(cpu: Int, memory: Int, network: Int, agents: Int) {
        self.cpu = Self.level(cpu)
        self.memory = Self.level(memory)
        self.network = Self.level(network)
        self.agents = Self.level(agents)
    }

    /// A row's level.
    public subscript(row: MeterRow) -> Int {
        switch row {
        case .cpu: cpu
        case .memory: memory
        case .network: network
        case .agents: agents
        }
    }

    private static func level(_ level: Int) -> Int {
        min(max(level, MeterPicture.levels.lowerBound), MeterPicture.levels.upperBound)
    }
}
