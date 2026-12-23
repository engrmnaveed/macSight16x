// SPDX-License-Identifier: Apache-2.0

/// A key of the System Management Controller that the project reads, and no other can be made: the number of fans, and
/// the speed, the minimum and the maximum of each (docs/decisions.md #42 C).
///
/// The keys are not documented. Their names, and that they are what they seem, is what spike S2 saw
/// (docs/engineering/spikes/S2-sensors.md §4.3).
struct FanKey: Hashable, Sendable {
    /// How a key's value is laid out: the type the controller names, and its size in bytes.
    enum Layout: Sendable {
        /// `ui8 `: one byte, a whole number.
        case byte
        /// `flt `: a 32-bit floating point number, its lowest byte first.
        case float

        var typeCode: UInt32 {
            switch self {
            case .byte: FanKey.code("ui8 ")
            case .float: FanKey.code("flt ")
            }
        }

        var size: Int {
            switch self {
            case .byte: 1
            case .float: 4
            }
        }
    }

    /// The keys of one fan.
    struct Fan: Sendable {
        let index: Int
        let speed: FanKey
        let minimum: FanKey
        let maximum: FanKey
    }

    /// How many fans the Mac has.
    static let count = FanKey("FNum", .byte)

    /// The keys of the ten fans there can be: the number in a key's name has one digit.
    static let fans = (0 ..< 10).map { index in
        Fan(
            index: index,
            speed: FanKey("F\(index)Ac", .float),
            minimum: FanKey("F\(index)Mn", .float),
            maximum: FanKey("F\(index)Mx", .float)
        )
    }

    /// The four characters of the key's name as a number, the first one highest. Set in this file only, so an extension
    /// in another file can add no key.
    private(set) var code: UInt32
    private(set) var layout: Layout

    private init(_ name: String, _ layout: Layout) {
        code = Self.code(name)
        self.layout = layout
    }

    private static func code(_ name: String) -> UInt32 {
        name.utf8.reduce(0) { $0 << 8 | UInt32($1) }
    }
}
