// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The value of a text option: its bytes as the file holds them, and the text they show, made when asked for.
///
/// The bytes are kept as read, so a block's values are never larger than the block, and a rewrite writes them back
/// exactly. The text is made from at most the first 4,096 bytes, up to the first zero byte (the draft says a zero
/// ends a string), with bytes that are not UTF-8 shown as replacement characters. Two flags say what it leaves out.
/// Printing or dumping a value gives only its length.
public struct PcapngText: Sendable, Hashable, Codable {
    /// The most bytes the text is made from: `ObservedString.byteLimit`, 4,096.
    public static let shownLimit = ObservedString.byteLimit

    /// The value's bytes, as the file holds them or as made from the text given.
    public let bytes: PcapngBytes

    /// Text for a new file. Refuses text with a zero character, which a reader takes as the end of the text, or
    /// longer than `shownLimit` UTF-8 bytes, which a reader shows cut: either way it would not read back the same.
    /// Observed text that was longer is already cut and marked, and is refused for that.
    public init(_ text: ObservedString) throws(PcapngWriteError) {
        let utf8 = Array(text.untrusted.utf8)
        guard !utf8.contains(0) else { throw .zeroInText }
        guard !text.isTruncated, utf8.count <= Self.shownLimit else { throw .textTooLong }
        bytes = PcapngBytes(utf8)
    }

    /// A value as read from a file: any bytes.
    init(bytes: PcapngBytes) {
        self.bytes = bytes
    }

    /// The text: at most the first 4,096 bytes up to the first zero byte, with bytes that are not UTF-8 replaced.
    /// Untrusted. If replacements make it longer than `ObservedString.byteLimit`, it is cut and marked as well.
    public var text: ObservedString {
        var scalars = String.UnicodeScalarView()
        var decoder = UTF8()
        var iterator = shown.makeIterator()
        decoding: while true {
            switch decoder.decode(&iterator) {
            case let .scalarValue(scalar): scalars.append(scalar)
            case .error: scalars.append(Self.replacement)
            case .emptyInput: break decoding
            }
        }
        return ObservedString(String(scalars))
    }

    /// Whether the text was cut: the value has more than 4,096 bytes before any zero byte.
    public var isCut: Bool {
        (firstZero ?? bytes.count) > Self.shownLimit
    }

    /// Whether the value holds bytes the text does not show: past the cut, or other than zero after a zero byte.
    public var hasBytesNotShown: Bool {
        guard !isCut else { return true }
        guard let zero = firstZero else { return false }
        return bytes.untrusted[(zero + 1)...].contains { $0 != 0 }
    }

    /// Whether some of the bytes the text is made from are not UTF-8, and show as replacement characters.
    public var isMended: Bool {
        String(validating: shown, as: UTF8.self) == nil
    }

    /// The bytes the text is made from: up to the first zero byte, and never more than `shownLimit`.
    var shown: ArraySlice<UInt8> {
        bytes.untrusted.prefix(min(firstZero ?? bytes.count, Self.shownLimit))
    }

    private var firstZero: Int? {
        bytes.untrusted.firstIndex(of: 0)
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
