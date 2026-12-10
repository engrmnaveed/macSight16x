// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A custom option: a value whose meaning a private enterprise number defines.
///
/// The specification gives four codes: text or binary, each either free to copy to a new file or not.
public struct PcapngCustomOption: Sendable, Hashable, Codable {
    /// What a custom option holds.
    public enum Value: Sendable, Hashable, Codable {
        /// UTF-8 text. Untrusted, and cut to `ObservedString.byteLimit` when read.
        case text(ObservedString)
        /// Bytes. Untrusted.
        case binary([UInt8])
    }

    /// The private enterprise number of the organization that defines the value.
    public var enterpriseNumber: UInt32
    /// Whether a tool that rewrites the file may copy the option.
    public var isCopyable: Bool
    /// The value after the enterprise number.
    public var value: Value

    /// A custom option.
    public init(enterpriseNumber: UInt32, isCopyable: Bool, value: Value) {
        self.enterpriseNumber = enterpriseNumber
        self.isCopyable = isCopyable
        self.value = value
    }
}
