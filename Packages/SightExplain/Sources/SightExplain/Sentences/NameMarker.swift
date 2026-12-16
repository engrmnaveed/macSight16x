// SPDX-License-Identifier: Apache-2.0

/// The private-use characters that say, while a sentence is put together, where each name stands (the lead's ruling
/// G1 on M2-10). `SentenceName.placed(_:bracketed:)` puts a name's shown text between a start marker and the end
/// marker, the templates format the marked names into their words, and `SentenceReading` takes the markers out again,
/// keeping where each name stood. So a sentence's names are found from how it was formatted, never by searching its
/// text.
///
/// No name can hold a marker: every name made from text takes out every private-use character (`SentenceName`, step
/// 1), a host is ASCII, and an address and the formatter's numbers are made by the product. No key's words hold one
/// (`WordsKeyTests`), and a translation must not either (M1-22).
///
/// A start marker carries, in its low seven bits: the slot (three bits), whether the name was observed, whether the
/// styled reading quotes it, whether the plain reading does, and whether the name is the system's own, a fixed word of
/// the package's (`NameSpan.Origin.system`). A name is never both observed and the system's: a marker that says so
/// stands for no start.
enum NameMarker {
    /// The end of a name.
    static let end: Unicode.Scalar = "\u{E000}"

    /// The first start marker; the others follow it.
    static let firstStart: UInt32 = 0xE100

    /// Every scalar a reading takes out as a marker, those no start decodes included.
    static let scalars: ClosedRange<UInt32> = 0xE000 ... 0xE1FF

    /// Whether a scalar is in the markers' range.
    static func isMarker(_ scalar: Unicode.Scalar) -> Bool {
        scalars.contains(scalar.value)
    }

    /// What a start marker says of the name after it.
    struct Start: Equatable {
        let slot: NameSpan.Slot
        let origin: NameSpan.Origin
        let isQuotedInStyledText: Bool
        let isQuotedInPlainText: Bool

        /// The bit that says a name was observed.
        private static let observedBit = 0b1000
        /// The bit that says the name is the system's own fixed word.
        private static let systemBit = 0b1000000
        /// How many start markers there are, those no start decodes included.
        static let count: UInt32 = 0x80

        init(slot: NameSpan.Slot, origin: NameSpan.Origin, isQuotedInStyledText: Bool, isQuotedInPlainText: Bool) {
            self.slot = slot
            self.origin = origin
            self.isQuotedInStyledText = isQuotedInStyledText
            self.isQuotedInPlainText = isQuotedInPlainText
        }

        /// The start a marker stands for, or `nil` when it stands for none.
        init?(_ scalar: Unicode.Scalar) {
            let slots = NameSpan.Slot.allCases
            guard scalar.value >= firstStart, scalar.value < firstStart + Self.count else { return nil }
            let code = Int(scalar.value - firstStart)
            guard code & 0b111 < slots.count else { return nil }
            let origin: NameSpan.Origin
            switch (code & Self.observedBit != 0, code & Self.systemBit != 0) {
            case (true, true): return nil
            case (true, false): origin = .observed
            case (false, true): origin = .system
            case (false, false): origin = .dataFile
            }
            self.init(
                slot: slots[code & 0b111],
                origin: origin,
                isQuotedInStyledText: code & 0b10000 != 0,
                isQuotedInPlainText: code & 0b100000 != 0
            )
        }

        /// The marker that stands for this start.
        var scalar: Unicode.Scalar {
            let slot = NameSpan.Slot.allCases.firstIndex(of: slot) ?? 0
            let origin = switch origin {
            case .observed: Self.observedBit
            case .dataFile: 0
            case .system: Self.systemBit
            }
            let code = slot | origin | (isQuotedInStyledText ? 0b10000 : 0) | (isQuotedInPlainText ? 0b100000 : 0)
            return Unicode.Scalar(firstStart + UInt32(code)) ?? end
        }
    }

    /// The system's own name, a fixed word of the package's, between the markers that give it a span of the system's
    /// origin (`NameSpan.Origin.system`) where `slot` says. Neither reading quotes it: it is never observed text.
    static func system(_ word: String, slot: NameSpan.Slot) -> String {
        let start = Start(slot: slot, origin: .system, isQuotedInStyledText: false, isQuotedInPlainText: false)
        return String(start.scalar) + word + String(end)
    }

    /// The package's quotation marks, as the key `PhraseKey.quoted` puts them around a name: what stands before the
    /// name and what stands after it.
    static func quotationMarks() -> (open: String, close: String) {
        let around = PhraseKey.quoted.text(String(end))
        let parts = around.split(separator: Character(end), maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return ("\u{201C}", "\u{201D}") }
        return (String(parts[0]), String(parts[1]))
    }
}
