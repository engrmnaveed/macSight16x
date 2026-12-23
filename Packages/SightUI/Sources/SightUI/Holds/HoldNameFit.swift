// SPDX-License-Identifier: Apache-2.0

import CoreText
import Foundation
import SwiftUI

/// Cuts the names in a text of the hold prompt to the room one name has, measured in the font it is drawn in
/// (views.md §12.13).
///
/// A program chooses its own name, and how much room a number of characters takes is the font's to say. Forty letters
/// can be nine lines wide, and in some fonts a row of one joined letter climbs over the lines above. So a name is drawn
/// no wider than `width`, and none of its ink reaches the letters of the line above it or below it.
///
/// What is left out is left out visibly:
/// - A name whose ink leaves its line ends before the letter it does so with.
/// - A name that is too wide is cut in its middle, as Finder cuts a file's: a program is known by how its name begins,
///   a host by how it ends. One that shows an ellipsis at its end already is cut there again.
///
/// Where Urdu is among the Mac's languages Arabic letters are drawn in such a font, and about 4% of ordinary words in
/// them lose letters in the sentence (views.md §12.13). VoiceOver reads every name whole, from the plain reading.
struct HoldNameFit {
    /// The widest a name is drawn.
    let width: CGFloat

    /// The distance between two lines of the text.
    let lineHeight: CGFloat

    /// The text with every name in it that has too little room cut. `font` gives the font a name's own is drawn in.
    func fitted(_ text: AttributedString, font: (Font) -> CTFont) -> AttributedString {
        var fitted = AttributedString()
        for run in text.runs {
            let part = text[run.range]
            if run[ActivityNameRun.self] != nil, let own = run.font,
               let cut = cut(String(part.characters), font: font(own))
            {
                fitted.append(AttributedString(cut, attributes: run.attributes))
            } else {
                fitted.append(AttributedString(part))
            }
        }
        return fitted
    }

    /// How wide the words of a text are that are no name's. They are drawn in the text's own font, `words`.
    static func widthAroundNames(_ text: AttributedString, words: CTFont) -> CGFloat {
        text.runs.filter { $0[ActivityNameRun.self] == nil }
            .reduce(0) { $0 + CTLine.of(String(text[$1.range].characters), font: words).width }
    }

    /// The name with a part left out, or `nil` where it fits as it is.
    func cut(_ name: String, font: CTFont) -> String? {
        let place = Place(font: font, width: width, lineHeight: lineHeight)
        guard !place.fits(name) else { return nil }
        // The isolate around a name that is not all ASCII stays around what is left of it.
        var letters = Array(name)
        let isIsolated = letters.first == Self.isolate && letters.last == Self.endOfIsolate
        if isIsolated {
            letters = letters.dropFirst().dropLast()
        }
        var isCutAtItsEnd = letters.last == Self.ellipsis
        if isCutAtItsEnd {
            letters.removeLast()
        }
        let inLine = Self.most(of: letters.count) { place.isInLine(Self.beginning(letters, $0)) }
        if inLine < letters.count {
            letters = Array(letters.prefix(inLine))
            isCutAtItsEnd = true
        }
        let shape = isCutAtItsEnd ? Self.beginning : Self.ends
        let shown = shape(letters, Self.most(of: letters.count) { place.fits(shape(letters, $0)) })
        return isIsolated ? "\(Self.isolate)\(shown)\(Self.endOfIsolate)" : shown
    }

    /// The largest number up to `count` that holds, or 0. Every number is asked, from the largest: a longer text is not
    /// always a wider or a higher one, since letters change as they join.
    private static func most(of count: Int, where holds: (Int) -> Bool) -> Int {
        (1 ... max(count, 1)).reversed().first(where: holds) ?? 0
    }

    /// The first letters of a name and the ellipsis.
    private static func beginning(_ letters: [Character], _ count: Int) -> String {
        String(trimmed(letters.prefix(count)) + [ellipsis])
    }

    /// The first and the last letters of a name, the ellipsis between them.
    private static func ends(_ letters: [Character], _ count: Int) -> String {
        let last = letters.suffix(count / 2).drop { $0.isWhitespace }
        return String(trimmed(letters.prefix(count - count / 2)) + [ellipsis] + last)
    }

    /// The letters with no space at their end, where the ellipsis comes.
    private static func trimmed(_ letters: ArraySlice<Character>) -> [Character] {
        letters.reversed().drop { $0.isWhitespace }.reversed()
    }

    private static let ellipsis: Character = "\u{2026}"
    private static let isolate: Character = "\u{2068}"
    private static let endOfIsolate: Character = "\u{2069}"
}

/// The place a name has in a line of text.
private struct Place {
    let font: CTFont
    let width: CGFloat
    let lineHeight: CGFloat

    func fits(_ name: String) -> Bool {
        let line = CTLine.of(name, font: font)
        return line.width <= width && isInLine(line)
    }

    /// Whether the name's ink stays between the foot of the line above and the head of the capitals below. It may touch
    /// them by a twelfth of a small letter's height, half a stroke, which real words of real scripts need.
    func isInLine(_ name: String) -> Bool {
        isInLine(CTLine.of(name, font: font))
    }

    private func isInLine(_ line: CTLine) -> Bool {
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let above = lineHeight + CTFontGetXHeight(font) / 12
        return ink.isNull || (ink.maxY <= above && -ink.minY <= above - CTFontGetCapHeight(font))
    }
}

private extension CTLine {
    /// A text on one line in a font, as it would be drawn.
    static func of(_ text: String, font: CTFont) -> CTLine {
        let key = NSAttributedString.Key(kCTFontAttributeName as String)
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [key: font]))
    }

    var width: CGFloat {
        CTLineGetTypographicBounds(self, nil, nil, nil)
    }
}
