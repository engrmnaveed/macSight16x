// SPDX-License-Identifier: Apache-2.0

/// Which kind of core each core is: its performance level, where level 0 is the highest-performance kind
/// (`hw.perflevelN` in `<sys/sysctl.h>`).
struct CoreLayout: Sendable, Codable, Hashable {
    /// The level of the core at each index.
    let levelOfCore: [Int]

    /// The levels that have at least one core, lowest first, each once.
    var levels: [Int] {
        Set(levelOfCore).sorted()
    }

    /// The layout documented interfaces give for this many cores.
    ///
    /// With one level, every core is in it. With more than one, no documented interface says which core is of which
    /// kind (docs/engineering/vitals/cpu.md), so there is no layout; nor is there when the level count is unknown.
    static func documented(levelCount: Int?, coreCount: Int) -> CoreLayout? {
        guard levelCount == 1, coreCount > 0 else { return nil }
        return CoreLayout(levelOfCore: Array(repeating: 0, count: coreCount))
    }
}
