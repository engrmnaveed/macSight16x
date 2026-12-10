// SPDX-License-Identifier: Apache-2.0

/// What the decision table's header says about the whole table: which policy and knowledge base it was compiled
/// from, the mode, the thresholds and hold defaults, and two flags.
///
/// Encoded in the first 64 bytes (policy-engine §8.1): the mark `SGDT`, the format version, the header's length, the
/// table's length, a CRC-32 of every byte after that field, then these values, the number of sections, and zeros.
public struct TableHeader: Sendable, Hashable {
    /// The policy's generation, so the filter can tell a newer table from an older one.
    public let generation: UInt64

    /// The knowledge base the table was compiled with.
    public let knowledgeBase: DestinationClasses.Identity

    /// The mode.
    public let mode: Mode

    /// The thresholds, hold timeout and cap, and what a timed-out hold becomes.
    public let settings: PolicySettings

    /// Whether every confirmed agent and bot is paused.
    public let allAgentsPaused: Bool

    /// Whether the public suffix list was refused or not read when the table was compiled. Then no domain could be
    /// checked, and every domain that would let a flow through matches as an exact host instead (policy-engine §8.2).
    public let suffixListNotKnown: Bool

    /// The format version the table is in.
    public var version: UInt16 {
        TableLimits.version
    }

    /// The four bytes every table starts with.
    static let mark: [UInt8] = Array("SGDT".utf8)

    static let allAgentsPausedFlag: UInt8 = 1
    static let suffixListNotKnownFlag: UInt8 = 2
}
