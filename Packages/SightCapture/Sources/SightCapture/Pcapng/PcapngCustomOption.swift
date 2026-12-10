// SPDX-License-Identifier: Apache-2.0

/// A custom option: a value whose meaning a private enterprise number defines.
///
/// The specification gives four codes: text or binary, each either free to copy to a new file or not. One that says
/// not to copy it and was read from a file is never carried into a rewrite (the draft, section 3.5.1): the reader
/// marks it, and the writer leaves it out. A caller who makes one for a new file gets it written.
public struct PcapngCustomOption: Sendable, Hashable, Codable {
    /// What a custom option holds.
    public enum Value: Sendable, Hashable, Codable {
        /// UTF-8 text.
        case text(PcapngText)
        /// Bytes. Untrusted.
        case binary(PcapngBytes)
    }

    /// The private enterprise number of the organization that defines the value.
    public let enterpriseNumber: UInt32
    /// Whether a tool that rewrites the file may copy the option.
    public let isCopyable: Bool
    /// The value after the enterprise number.
    public let value: Value
    /// Whether the option was read from a file and says not to copy it, so that the writer leaves it out.
    public let isLeftOutOfRewrites: Bool

    /// A custom option for a new file, which the writer writes whether or not it may be copied later.
    public init(enterpriseNumber: UInt32, isCopyable: Bool, value: Value) {
        self.init(enterpriseNumber: enterpriseNumber, isCopyable: isCopyable, value: value, fromFile: false)
    }

    /// A custom option as read from a file: one that says not to copy it is marked to be left out of rewrites.
    init(enterpriseNumber: UInt32, isCopyable: Bool, value: Value, fromFile: Bool) {
        self.enterpriseNumber = enterpriseNumber
        self.isCopyable = isCopyable
        self.value = value
        isLeftOutOfRewrites = fromFile && !isCopyable
    }
}
