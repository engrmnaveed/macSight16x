// SPDX-License-Identifier: Apache-2.0

import SightCore

extension SentenceName {
    /// The first-strong isolate: the text after it takes its direction from its own first letter.
    static let firstStrongIsolate: Unicode.Scalar = "\u{2068}"

    /// The pop directional isolate, which ends the isolate.
    static let popDirectionalIsolate: Unicode.Scalar = "\u{2069}"

    /// What a cut name ends with.
    static let ellipsis = "\u{2026}"

    /// Steps 1 to 3: the text cleaned for display, with single spaces and no combining mark first, or `nil` when
    /// nothing readable is left.
    static func readable(_ text: ObservedString) -> String? {
        guard let cleaned = text.displayText else { return nil }
        var scalars = String.UnicodeScalarView()
        var spaceWaiting = false
        for scalar in cleaned.unicodeScalars {
            if scalar.properties.isWhitespace {
                spaceWaiting = true
                continue
            }
            if scalars.isEmpty, isMark(scalar) {
                // A mark first would attach to whatever the sentence draws before the name.
                continue
            }
            if spaceWaiting, !scalars.isEmpty {
                scalars.append(" ")
            }
            spaceWaiting = false
            scalars.append(scalar)
        }
        return scalars.contains(where: isReadable) ? String(scalars) : nil
    }

    /// Step 4: what is kept of a readable name, without its ellipsis, and whether it was cut; `nil` when nothing
    /// readable is left before the cut.
    static func cut(_ text: String) -> (kept: String?, isCut: Bool) {
        var kept: [Character] = []
        var isCut = false
        for character in text {
            if character.unicodeScalars.count > maximumScalarsPerCharacter || kept.count == maximumCharacters {
                isCut = true
                break
            }
            kept.append(character)
        }
        guard isCut else { return (text, false) }
        // Room for the ellipsis, and nothing before it that draws as a gap or joins to it.
        kept = Array(kept.prefix(maximumCharacters - 1))
        var scalars = Array(String(kept).unicodeScalars)
        while let last = scalars.last, last.properties.isWhitespace || isJoiner(last) {
            scalars.removeLast()
        }
        guard scalars.contains(where: isReadable) else { return (nil, true) }
        return (String(String.UnicodeScalarView(scalars)), true)
    }

    /// Step 5: the kept text with its ellipsis if it was cut, wrapped in an isolate pair if it is not all ASCII. The
    /// ellipsis, which is not ASCII, belongs to the name and goes inside the pair, but does not make an ASCII name
    /// need one.
    static func isolated(_ kept: String, isCut: Bool) -> String {
        let shown = isCut ? kept + ellipsis : kept
        guard kept.unicodeScalars.contains(where: { !$0.isASCII }) else { return shown }
        var wrapped = String.UnicodeScalarView()
        wrapped.append(firstStrongIsolate)
        wrapped.append(contentsOf: shown.unicodeScalars)
        wrapped.append(popDirectionalIsolate)
        return String(wrapped)
    }

    /// Whether a scalar is a combining mark: nonspacing, spacing or enclosing.
    static func isMark(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .nonspacingMark, .spacingMark, .enclosingMark: true
        default: false
        }
    }

    /// Whether a scalar is the zero-width joiner or non-joiner.
    static func isJoiner(_ scalar: Unicode.Scalar) -> Bool {
        scalar.value == 0x200C || scalar.value == 0x200D
    }

    /// Whether a scalar shows something to read, as display cleaning decides it: not white space, not
    /// default-ignorable, and not the blank Braille pattern.
    static func isReadable(_ scalar: Unicode.Scalar) -> Bool {
        !scalar.properties.isWhitespace && !scalar.properties.isDefaultIgnorableCodePoint && scalar.value != 0x2800
    }
}
