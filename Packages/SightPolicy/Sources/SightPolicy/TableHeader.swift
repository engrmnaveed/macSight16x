// SPDX-License-Identifier: Apache-2.0

/// What the decision table's header says about the whole table: its generation, which knowledge base and registry it
/// was compiled with, the mode, the thresholds and hold defaults, and five flags.
///
/// Encoded in the first 80 bytes (policy-engine §8.1): the mark `SGDT`, the format version, the header's length, the
/// table's length, a CRC-32 of every byte after that field, then these values, the number of sections, and zeros.
public struct TableHeader: Sendable, Hashable {
    /// The table's generation, which the app raises with every table it compiles and sends. The filter takes a table
    /// only if its generation is higher than that of the table it holds (policy-engine §8.4).
    public let generation: UInt64

    /// The knowledge base the table was compiled with.
    public let knowledgeBase: DataIdentity

    /// The agent registry the table was compiled with.
    public let registry: DataIdentity

    /// The mode.
    public let mode: Mode

    /// The thresholds, hold timeout and cap, and what a timed-out hold becomes.
    public let settings: PolicySettings

    /// Whether every confirmed agent and bot is paused.
    public let allAgentsPaused: Bool

    /// Whether the public suffix list was refused or not read when the table was compiled. Then no domain could be
    /// checked: every domain that would let a flow through matches as an exact host instead, and a name under any
    /// other domain matches it unconfirmed (policy-engine §8.2).
    public let suffixListNotKnown: Bool

    /// Whether some of what actors and this Mac had already reached was left out so that the table fits. What is
    /// left out only looks new (policy-engine §8.2).
    public let knownShed: Bool

    /// Whether some actors' usual uploads were left out so that the table fits. Then an actor with none in the table
    /// counts as usually uploading nothing (policy-engine §8.2).
    public let usualUploadsShed: Bool

    /// Whether some sessions the app knows were left out so that the table fits, or because the app gave two
    /// different sessions for one root. A session not in the table counts as one whose bounds are not fully known
    /// (policy-engine §8.2).
    public let sessionsShed: Bool

    /// The format version the table is in.
    public var version: UInt16 {
        TableLimits.version
    }

    /// Where the header's spare bytes start. They are zero: a later use of them is a new version.
    static let spareOffset = 70

    /// The four bytes every table starts with.
    static let mark: [UInt8] = Array("SGDT".utf8)

    static let allAgentsPausedFlag: UInt8 = 1
    static let suffixListNotKnownFlag: UInt8 = 2
    static let knownShedFlag: UInt8 = 4
    static let usualUploadsShedFlag: UInt8 = 8
    static let sessionsShedFlag: UInt8 = 16

    /// Every flag bit this version defines.
    static let knownFlags: UInt8 = allAgentsPausedFlag | suffixListNotKnownFlag | knownShedFlag | usualUploadsShedFlag
        | sessionsShedFlag

    /// The flags byte.
    var flags: UInt8 {
        (allAgentsPaused ? Self.allAgentsPausedFlag : 0)
            | (suffixListNotKnown ? Self.suffixListNotKnownFlag : 0)
            | (knownShed ? Self.knownShedFlag : 0)
            | (usualUploadsShed ? Self.usualUploadsShedFlag : 0)
            | (sessionsShed ? Self.sessionsShedFlag : 0)
    }
}
