// SPDX-License-Identifier: Apache-2.0

/// An option this package does not interpret, kept as its code and value bytes.
///
/// The reader keeps every option of a block whose code it does not read into a field, including the codes the
/// specification reserves for local use (high bit set), and the writer writes these back as they are. An option a
/// later version defines can so pass through without a change to any public type. Its value is untrusted bytes.
///
/// The one exception is an option of an obsolete packet block whose code the specification gives a meaning in an
/// enhanced packet only. The packet is written back as an enhanced one, where the option would say something its file
/// did not, so the reader marks it and the writer leaves it out.
public struct PcapngOption: Sendable, Hashable, Codable {
    /// The option's code.
    public let code: UInt16
    /// The option's value, without padding.
    public let value: PcapngBytes
    /// Whether the option was read from an obsolete packet block and its code means something else in the block it
    /// would be written to, so that the writer leaves it out.
    public let isLeftOutOfRewrites: Bool

    /// An option with this code and value.
    public init(code: UInt16, value: PcapngBytes) {
        self.init(code: code, value: value, isLeftOutOfRewrites: false)
    }

    /// An option as read from a file.
    init(code: UInt16, value: PcapngBytes, isLeftOutOfRewrites: Bool) {
        self.code = code
        self.value = value
        self.isLeftOutOfRewrites = isLeftOutOfRewrites
    }
}
