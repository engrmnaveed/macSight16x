// SPDX-License-Identifier: Apache-2.0

/// How a connection was joined to its process and session, as one stored bit mask. Each flag weakens what a reader
/// may say of the attribution.
public struct JoinFlags: OptionSet, Sendable, Hashable {
    public let rawValue: Int64

    /// Makes flags from their bits.
    public init(rawValue: Int64) {
        self.rawValue = rawValue
    }

    /// The answer was made while facts the recognizer needs were still on their way, and may be revised once.
    public static let provisional = JoinFlags(rawValue: 1 << 0)
    /// The join was made inside a gap of the process stream.
    public static let insideProcessGap = JoinFlags(rawValue: 1 << 1)
    /// The join was made after the wait for the process stream ran out, with the latest answer.
    public static let afterWait = JoinFlags(rawValue: 1 << 2)
    /// The answer names no session while the attribution memory may have lost sessions.
    public static let mayHaveLostSession = JoinFlags(rawValue: 1 << 3)
    /// A provisional answer was replaced, once: by the final one, or by an earlier one that names a browser.
    public static let revised = JoinFlags(rawValue: 1 << 4)

    /// Every flag.
    public static let all: JoinFlags = [.provisional, .insideProcessGap, .afterWait, .mayHaveLostSession, .revised]

    /// Reads a stored mask, or refuses one with a bit no flag has.
    public init(code: Int64) throws(FlowValueRefusal) {
        guard code >= 0, JoinFlags.all.isSuperset(of: JoinFlags(rawValue: code)) else { throw .unknownCode }
        self.init(rawValue: code)
    }

    /// The mask as the store keeps it.
    public var code: Int64 {
        rawValue
    }
}
