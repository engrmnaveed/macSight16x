// SPDX-License-Identifier: Apache-2.0

/// What the System Management Controller answered to a block. Its bytes are checked before anything is read from them,
/// since nothing promises their layout.
struct SMCReply: Sendable {
    private let bytes: [UInt8]

    /// Takes an answer, or gives `nil` when it is not of the one size there is, or says that the question failed: that
    /// there is no such key, for one.
    init?(_ bytes: [UInt8]) {
        guard bytes.count == SMCBlock.size, bytes[40] == 0 else { return nil }
        self.bytes = bytes
    }

    /// Whether this answer to a question about a key's layout names the one the project knows.
    func says(_ layout: FanKey.Layout) -> Bool {
        number(at: 28) == UInt32(layout.size) && number(at: 32) == layout.typeCode
    }

    /// The value in this answer to a question for one.
    func value(_ layout: FanKey.Layout) -> Double {
        switch layout {
        case .byte: Double(bytes[48])
        case .float: Double(Float(bitPattern: number(at: 48)))
        }
    }

    /// Four bytes as a number, the lowest first.
    private func number(at offset: Int) -> UInt32 {
        bytes[offset ..< offset + 4].reversed().reduce(0) { $0 << 8 | UInt32($1) }
    }
}
