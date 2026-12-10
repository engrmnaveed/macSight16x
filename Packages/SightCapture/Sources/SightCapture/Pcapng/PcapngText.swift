// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The value of a text option: its bytes as the file holds them, and the text they show, made when asked for.
///
/// The bytes are kept as read, so a block's values are never larger than the block, and a rewrite writes them back
/// exactly. The text is made from the bytes before the first zero byte (the draft says a zero ends a string), whole
/// characters at a time, for as long as the bytes taken and the text made each stay within 4,096 bytes; a byte that
/// is not UTF-8 shows as a replacement character. Three flags say what it leaves out or changes. Printing or dumping
/// a value gives only its length.
public struct PcapngText: Sendable, Hashable, Codable {
    /// The most bytes the text is made from, and the most the text made from them takes: `ObservedString.byteLimit`,
    /// 4,096.
    public static let shownLimit = ObservedString.byteLimit

    /// The value's bytes, as the file holds them or as made from the text given.
    public let bytes: PcapngBytes

    /// Text for a new file. Refuses text with a zero character, which a reader takes as the end of the text, or
    /// longer than `shownLimit` UTF-8 bytes, which a reader shows cut: either way it would not read back the same.
    /// Observed text longer than that is already cut and marked, and is refused for the mark.
    public init(_ text: ObservedString) throws(PcapngWriteError) {
        let utf8 = Array(text.untrusted.utf8)
        guard !utf8.contains(0) else { throw .zeroInText }
        // An observed text is never longer than `shownLimit`; one that was longer is marked as truncated.
        guard !text.isTruncated else { throw .textTooLong }
        bytes = PcapngBytes(utf8)
    }

    /// A value as read from a file: any bytes.
    init(bytes: PcapngBytes) {
        self.bytes = bytes
    }

    /// The text: the whole characters made from the bytes before the first zero byte, for as long as the bytes
    /// taken and the text made each stay within `shownLimit`, with a byte that is not UTF-8 replaced. Untrusted.
    public var text: ObservedString {
        ObservedString(decoded.text)
    }

    /// Whether the text stands for less than all the bytes before the first zero byte: the limit cut it.
    public var isCut: Bool {
        decoded.taken < (firstZero ?? bytes.count)
    }

    /// Whether some of the bytes the text stands for are not UTF-8, and show as replacement characters.
    public var isMended: Bool {
        decoded.isMended
    }

    /// Whether the value holds bytes the text does not show: past the cut, or other than zero after a zero byte.
    public var hasBytesNotShown: Bool {
        guard !isCut else { return true }
        guard let zero = firstZero else { return false }
        return bytes.untrusted[(zero + 1)...].contains { $0 != 0 }
    }

    /// The bytes the text stands for: never more than `shownLimit`, and never part of a character.
    var shown: ArraySlice<UInt8> {
        bytes.untrusted.prefix(decoded.taken)
    }

    private var firstZero: Int? {
        bytes.untrusted.firstIndex(of: 0)
    }

    /// What decoding the bytes gives: the text, how many bytes it stands for, and whether any were not UTF-8.
    private struct Decoded {
        var text: String
        var taken: Int
        var isMended: Bool
    }

    private var decoded: Decoded {
        var scalars = String.UnicodeScalarView()
        var taken = 0
        var size = 0
        var isMended = false
        var parser = Unicode.UTF8.ForwardParser()
        var iterator = bytes.untrusted.prefix(firstZero ?? bytes.count).makeIterator()
        decoding: while true {
            let scalar: Unicode.Scalar
            let width: Int
            let valid: Bool
            switch parser.parseScalar(from: &iterator) {
            case let .valid(encoded):
                (scalar, width, valid) = (Unicode.UTF8.decode(encoded), encoded.count, true)
            case let .error(length):
                (scalar, width, valid) = (Self.replacement, length, false)
            case .emptyInput:
                break decoding
            }
            // Whole characters only: one that would take the text past the limit is left out. The bytes taken never
            // pass the text's size (a replacement character takes three bytes for at most three), so never the limit.
            let shownWidth = UTF8.width(scalar)
            guard size + shownWidth <= Self.shownLimit else { break decoding }
            scalars.append(scalar)
            taken += width
            size += shownWidth
            isMended = isMended || !valid
        }
        return Decoded(text: String(scalars), taken: taken, isMended: isMended)
    }

    private static let replacement: Unicode.Scalar = "\u{FFFD}"
}

extension PcapngText: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// The length, and never the text.
    public var description: String {
        "<text of \(bytes.count) bytes>"
    }

    /// The length, and never the text.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a record does not print the text.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
