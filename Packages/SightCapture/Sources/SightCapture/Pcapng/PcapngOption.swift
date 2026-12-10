// SPDX-License-Identifier: Apache-2.0

/// An option this package does not interpret, kept as its code and value bytes.
///
/// The reader keeps every option of a block whose code it does not read into a field, including the codes the
/// specification reserves for local use (high bit set), and the writer writes these back as they are. An option a
/// later version defines can so pass through without a change to any public type. Its value is untrusted bytes.
public struct PcapngOption: Sendable, Hashable, Codable {
    /// The option's code.
    public var code: UInt16
    /// The option's value, without padding.
    public var value: PcapngBytes

    /// An option with this code and value.
    public init(code: UInt16, value: PcapngBytes) {
        self.code = code
        self.value = value
    }
}
