// SPDX-License-Identifier: Apache-2.0

/// How close a view looks, and so how much of a thing it says: 1×, 4× and 16× (copy guide §2, "Vocabulary by depth":
/// "At 1×", "At 4×" and "At 16×").
///
/// 1× shows sentences and service names; 4× adds rows, host names and tool names; 16× adds PIDs, protocols and raw
/// values. The raw value is the multiple: each step shows four times as much as the one before. It is here, in
/// `SightCore`, so the interface that lets someone choose a depth and the sentences that change with it use one type.
public enum Depth: Int, CaseIterable, Comparable, Sendable, Codable, Hashable {
    /// 1×: sentences.
    case glance = 1
    /// 4×: rows.
    case detail = 4
    /// 16×: the instrument.
    case inspect = 16

    public static func < (lhs: Depth, rhs: Depth) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    /// One step deeper, or `nil` at 16×.
    public var deeper: Depth? {
        Self.allCases.first { $0 > self }
    }

    /// One step shallower, or `nil` at 1×.
    public var shallower: Depth? {
        Self.allCases.last { $0 < self }
    }

    /// The next depth deeper than this one among `allowed`, or this one when there is none.
    public func deeper(within allowed: [Depth]) -> Depth {
        allowed.filter { $0 > self }.min() ?? self
    }

    /// The next depth shallower than this one among `allowed`, or this one when there is none.
    public func shallower(within allowed: [Depth]) -> Depth {
        allowed.filter { $0 < self }.max() ?? self
    }

    /// This depth if `allowed` has it; otherwise the deepest allowed one that is not deeper, or else the shallowest
    /// allowed one. With nothing allowed, this depth.
    public func clamped(to allowed: [Depth]) -> Depth {
        if allowed.contains(self) {
            return self
        }
        return allowed.filter { $0 < self }.max() ?? allowed.min() ?? self
    }
}
