// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// How close a view looks: the depth dial's 1×, 4× and 16× (artboard 00, S1; screen-spec, shared rules).
///
/// 1× shows sentences and service names; 4× adds rows, host names and tool names; 16× adds PIDs, protocols and raw
/// values. The raw value is the multiple, and the number of cells in the dial's glyph: each step splits every cell
/// in four, and the 16× glyph is the mark (design system §7).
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

    /// The number of cells in the dial's glyph: 1, 4 or 16.
    public var cells: Int {
        rawValue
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

    /// The multiple as the dial shows it: "1×".
    public var shown: String {
        switch self {
        case .glance: WindowText.glanceShown
        case .detail: WindowText.detailShown
        case .inspect: WindowText.inspectShown
        }
    }

    /// Its name, as VoiceOver reads the dial's segment: "Glance".
    public var name: String {
        switch self {
        case .glance: WindowText.glance
        case .detail: WindowText.detail
        case .inspect: WindowText.inspect
        }
    }

    /// Its help tag (artboard 00): "Glance. Sentences."
    public var help: String {
        switch self {
        case .glance: WindowText.glanceHelp
        case .detail: WindowText.detailHelp
        case .inspect: WindowText.inspectHelp
        }
    }
}

public extension EnvironmentValues {
    /// The depth the current section is seen at (architecture §7). The window sets it from its state; a view that
    /// shows more at 4× or 16× reads it. 1× unless set.
    @Entry var sightDepth: Depth = .glance
}
