// SPDX-License-Identifier: Apache-2.0

/// What is sent to the System Management Controller: 80 bytes that ask one thing about one fan key.
///
/// The controller can also be written to, which is how fans are set. This project only reads (docs/decisions.md #42 C).
/// So this type makes a block in two ways, each of them a question, and the compiler lets no other file add a third. A
/// cast gets past the compiler, but not past `SMCConnection`, which sends nothing that is not one of these questions.
///
/// The layout is not documented; it is the one spike S2 used (docs/engineering/spikes/S2-sensors.md §10).
struct SMCBlock: Sendable {
    /// The size of a block, and of the answer to it.
    static let size = 80

    /// What can be asked. This is the whole list.
    private enum Question: UInt8 {
        case value = 5
        case layout = 9
    }

    /// Set in this file only, so an extension in another file can add no way to make a block.
    private(set) var bytes: [UInt8]

    /// Asks how the value of a key is laid out.
    static func layout(of key: FanKey) -> SMCBlock {
        SMCBlock(.layout, key, size: 0)
    }

    /// Asks for the value of a key, laid out as the project knows it.
    static func value(of key: FanKey) -> SMCBlock {
        SMCBlock(.value, key, size: UInt32(key.layout.size))
    }

    private init(_ question: Question, _ key: FanKey, size: UInt32) {
        var bytes = [UInt8](repeating: 0, count: Self.size)
        bytes.replaceSubrange(0 ..< 4, with: Self.lowestFirst(key.code))
        bytes.replaceSubrange(28 ..< 32, with: Self.lowestFirst(size))
        bytes[42] = question.rawValue
        self.bytes = bytes
    }

    private static func lowestFirst(_ number: UInt32) -> [UInt8] {
        withUnsafeBytes(of: number.littleEndian) { Array($0) }
    }
}
