// SPDX-License-Identifier: Apache-2.0

/// A run of text a filter looks for in a name, made ready once so that finding it takes one pass over the name
/// (the Knuth, Morris and Pratt search).
///
/// It is compared as UTF-8 bytes, which is the same as scalar by scalar: no scalar's bytes start inside another's, and
/// an ASCII byte is never part of a longer one, so folding the ASCII capitals folds nothing else.
struct FilterPiece: Sendable {
    /// The bytes, with ASCII capitals made lower case when `folds`.
    private let bytes: [UInt8]
    private let folds: Bool
    /// For each byte, how much of the piece still fits when the piece fits up to that byte and no further: the length
    /// of the longest shorter start of the piece that ends there.
    private let fallbacks: [Int]

    init(_ scalars: [Unicode.Scalar], folds: Bool) {
        let bytes = String(String.UnicodeScalarView(scalars)).utf8.map { folds ? Self.lowercased($0) : $0 }
        var fallbacks = [Int](repeating: 0, count: bytes.count)
        var fitted = 0
        for index in bytes.indices.dropFirst() {
            while fitted > 0, bytes[index] != bytes[fitted] {
                fitted = fallbacks[fitted - 1]
            }
            if bytes[index] == bytes[fitted] {
                fitted += 1
            }
            fallbacks[index] = fitted
        }
        self.bytes = bytes
        self.folds = folds
        self.fallbacks = fallbacks
    }

    /// How many bytes it is.
    var count: Int {
        bytes.count
    }

    /// Whether it is no text at all, as before a star that starts a value.
    var isEmpty: Bool {
        bytes.isEmpty
    }

    /// Whether the text has the piece at `start`, whole.
    func isFound(at start: Int, in text: Span<UInt8>) -> Bool {
        guard start >= 0, start + bytes.count <= text.count else { return false }
        return bytes.indices.allSatisfy { bytes[$0] == read(text[start + $0]) }
    }

    /// Whether the piece starts with the whole of the text.
    func starts(with text: Span<UInt8>) -> Bool {
        guard text.count <= bytes.count else { return false }
        return text.indices.allSatisfy { bytes[$0] == read(text[$0]) }
    }

    /// Where the first piece found from `start` on ends, or `nil` when none ends by `limit`. It reads each byte of the
    /// text once and never goes back: the fallbacks taken are at most as many as the bytes that fitted.
    func end(in text: Span<UInt8>, from start: Int, to limit: Int) -> Int? {
        end(from: start, to: limit) { text[$0] }
    }

    /// `end(in:from:to:)` over bytes read one at a time, so that a test can count the reads.
    func end(from start: Int, to limit: Int, byteAt: (Int) -> UInt8) -> Int? {
        guard !bytes.isEmpty else { return start }
        var fitted = 0
        var index = start
        while index < limit {
            let byte = read(byteAt(index))
            while fitted > 0, byte != bytes[fitted] {
                fitted = fallbacks[fitted - 1]
            }
            if byte == bytes[fitted] {
                fitted += 1
            }
            index += 1
            if fitted == bytes.count {
                return index
            }
        }
        return nil
    }

    private func read(_ byte: UInt8) -> UInt8 {
        folds ? Self.lowercased(byte) : byte
    }

    private static func lowercased(_ byte: UInt8) -> UInt8 {
        (UInt8(ascii: "A") ... UInt8(ascii: "Z")).contains(byte) ? byte | 0x20 : byte
    }
}
