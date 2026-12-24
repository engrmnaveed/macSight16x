// SPDX-License-Identifier: Apache-2.0

/// The screens of the first run in 1.0, in the order shown (D1, D2 and D6, and one of 1.0's own; M1-16, M6-15).
///
/// The frames' other three are not here: D3 asks for a system extension, D4 speaks of a learning period and D5 asks
/// about agents. 1.0 has none of them, and asks macOS for nothing.
public enum FirstRunScreen: Int, Sendable, Hashable, CaseIterable {
    /// What Sight is, and where its record is (D1).
    case welcome
    /// The vitals, which work already (D2).
    case vitals
    /// What Sight looks at, and what it doesn't show (M6-15, in the place of D3 to D5).
    case connections
    /// Where Sight is from now on, and two choices (D6).
    case menuBar

    /// Which screen it is, counted from 1.
    public var number: Int {
        rawValue + 1
    }

    /// The screen after this one, or `nil` on the last.
    public var next: FirstRunScreen? {
        FirstRunScreen(rawValue: rawValue + 1)
    }

    /// The screen before this one, or `nil` on the first.
    public var previous: FirstRunScreen? {
        FirstRunScreen(rawValue: rawValue - 1)
    }
}
