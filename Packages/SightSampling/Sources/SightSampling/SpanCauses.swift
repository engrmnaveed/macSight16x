// SPDX-License-Identifier: Apache-2.0

/// What went wrong between the sampling provider's last completed look and the next one: why things may have been
/// missed there.
public struct SpanCauses: OptionSet, Sendable, Hashable {
    public let rawValue: UInt8

    /// Makes a set of causes from its bits.
    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    /// The person turned the provider off for a while.
    public static let switchedOff = SpanCauses(rawValue: 1 << 0)

    /// A look could not read the list of processes, so it saw nothing.
    public static let sourceFailed = SpanCauses(rawValue: 1 << 1)

    /// A look, or a round of the fork watch that held the next look, was still running when the next look was due: the
    /// provider could not keep up.
    public static let overran = SpanCauses(rawValue: 1 << 2)

    /// A look's list of processes stopped at its cap. It sent its events and counts as completed; the span after it, to
    /// the next look, is what it may have missed. The cap on sockets is no cause: the status says when looks stopped
    /// there (`LookLimit`).
    public static let hitCap = SpanCauses(rawValue: 1 << 3)

    /// A look began later than its slot allows, though the look before it had ended in time: the Mac slept, or the
    /// process did not get to run.
    public static let wokeLate = SpanCauses(rawValue: 1 << 4)
}
