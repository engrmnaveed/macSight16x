// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightExplain

/// How the property reads a line: where the name's text stands, which characters a pair of the package's own
/// quotation marks or brackets encloses, and where the package's phrases are.
///
/// Marks are paired as a reader pairs them, whatever their source: quotation marks in order (the first with the
/// second, the third with the fourth), brackets by nesting. The package's own marks are those outside the name's text:
/// its quotation marks are U+201C and U+201D, its brackets "(" and ")". Inside the name's text every quotation mark of
/// N3's class (an apostrophe between two letters aside) and every bracket counts, so a mark the name brings can take a
/// package mark as its partner, and the pair then shelters nothing: a pair shelters what it encloses only when both of
/// its marks are the package's.
///
/// What the reader shares with the code, and so cannot check: its list of quotation marks is a copy of the code's
/// values, and it sees a sentence's start only after ASCII punctuation, not after a letter or a mark drawn as one.
struct LineReader {
    /// Words that start one of the package's sentences ("New:", "Held:", "Stopped:", "Busy:", and the reader's
    /// "You"), when they stand at a sentence's start and are followed, past any white space, by something that is not a
    /// letter, or by one of `verbs`.
    static let openers = ["new", "held", "stopped", "busy", "you"]

    /// The first two words of the package's actor phrases, and the same with "the" (ruling G5), at a sentence's start.
    static let phraseStarts = ["a tool", "a program", "the tool", "the program"]

    /// Words that follow an actor in the package's sentences.
    static let verbs: Set<String> = [
        "talked", "is", "was", "contacted", "sent", "received", "downloaded", "tried", "made", "had", "exchanged",
        "started", "kept", "allowed", "added", "through", "read", "accepts", "used", "can", "has", "ran", "using",
    ]

    /// The package's verb phrases and answers, wherever they stand, as whole words.
    static let phrases = [
        "talked to", "talking to", "last seen", "contacted", "sent", "received", "downloaded", "tried to send",
        "tried to reach", "made first contact", "made a connection", "connections to", "connections with",
        "had a connection", "exchanged data", "started working", "through", "for the first time", "waiting for you",
        "kept it stopped", "kept them stopped", "kept stopped", "no one answered", "stopped by itself",
        "stopped by themselves", "allowed it", "allowed them", "allowed once", "added it to", "added to its scope",
        "outside its scope", "nothing was sent", "sight held", "in another account",
        // The patterns that are not a connection's (pull request E).
        "read your", "accepts connections", "any device on your network", "this mac only", "used your", "was given",
        "can read", "can use", "can record", "can control", "hasn't in", "sight can see", "not what it does",
        "in this session", "and ran", "through the app",
        // The status sentences (pull request E).
        "is using most", "is held", "needs you now", "need you now", "to review when", "all quiet", "agents are paused",
        "protection is off", "stopped unexpectedly", "nothing new since", "is offline", "agents working",
    ]

    /// What ends a sentence or a clause before a sentence's start, once folded.
    static let ends: Set<Unicode.Scalar> = [".", ",", ":", ";", "!", "?"]

    let characters: [Character]
    let inName: [Bool]
    let sheltered: [Bool]
    /// The line folded for matching (compatibility forms, lower case, white space as one space), and the character
    /// each folded scalar came from.
    let folded: [Unicode.Scalar]
    let owners: [Int]

    init(_ line: String, nameAt ranges: [Range<Int>]) {
        let characters = Array(line)
        var inName = Array(repeating: false, count: characters.count)
        for range in ranges {
            for index in range {
                inName[index] = true
            }
        }
        self.characters = characters
        self.inName = inName
        var sheltered = Array(repeating: false, count: characters.count)
        for (open, close) in Self.quotationPairs(characters, inName) + Self.bracketPairs(characters)
            where !inName[open] && !inName[close]
        {
            for index in open + 1 ..< close {
                sheltered[index] = true
            }
        }
        self.sheltered = sheltered
        var folded: [Unicode.Scalar] = []
        var owners: [Int] = []
        for (index, character) in characters.enumerated() {
            for scalar in Self.fold(character) {
                folded.append(scalar.properties.isWhitespace ? " " : scalar)
                owners.append(index)
            }
        }
        self.folded = folded
        self.owners = owners
    }

    /// The quotation marks a reader pairs, in order.
    static func quotationPairs(_ characters: [Character], _ inName: [Bool]) -> [(Int, Int)] {
        var marks: [Int] = []
        for (index, character) in characters.enumerated() {
            if inName[index] {
                let previous = index > 0 ? characters[index - 1] : nil
                let next = index + 1 < characters.count ? characters[index + 1] : nil
                if isQuotationMark(character), !isSpared(character, after: previous, before: next) {
                    marks.append(index)
                }
            } else if character == "\u{201C}" || character == "\u{201D}" {
                marks.append(index)
            }
        }
        return stride(from: 0, to: marks.count - 1, by: 2).map { (marks[$0], marks[$0 + 1]) }
    }

    /// Marks a reader takes for quotation marks, written here apart from the code's own list so that a change to one
    /// shows against the other: the ornaments, and the marks drawn as double quotation marks. With them, every
    /// character that has Unicode's Quotation_Mark property, in itself or once folded.
    static let quotationLookAlikes: Set<UInt32> = [
        0x275B, 0x275C, 0x275D, 0x275E, 0x275F, 0x2760, 0x1F676, 0x1F677, 0x1F678, 0x02BA, 0x02DD, 0x02EE, 0x05F4,
        0x2033, 0x2036, 0x3003,
    ]

    /// Whether a reader takes a character for a quotation mark, read with the reader's own fold.
    static func isQuotationMark(_ character: Character) -> Bool {
        let scalars = Array(character.unicodeScalars)
            + Array(String(character).precomposedStringWithCompatibilityMapping.unicodeScalars)
        return scalars.contains { $0.properties.isQuotationMark || quotationLookAlikes.contains($0.value) }
    }

    /// The apostrophe as a reader may meet it inside a word: U+0027, U+2018, U+2019 and U+FF07.
    static let apostrophes: Set<Unicode.Scalar> = ["\u{27}", "\u{2018}", "\u{2019}", "\u{FF07}"]

    /// Ruling G10, read on its own: an apostrophe alone as a character, with a letter or a digit directly on each side
    /// in the line, is not a quotation mark; no other mark is spared.
    static func isSpared(_ character: Character, after previous: Character?, before next: Character?) -> Bool {
        let scalars = character.unicodeScalars
        guard scalars.count == 1, let only = scalars.first, apostrophes.contains(only),
              let before = previous?.unicodeScalars.first, let after = next?.unicodeScalars.first
        else { return false }
        return isWordScalar(before) && isWordScalar(after)
    }

    /// The brackets a reader pairs, by nesting; a closing one with nothing open pairs with nothing.
    static func bracketPairs(_ characters: [Character]) -> [(Int, Int)] {
        var open: [Int] = []
        var pairs: [(Int, Int)] = []
        for (index, character) in characters.enumerated() {
            let categories = fold(character).map(\.properties.generalCategory)
            if categories.contains(.openPunctuation) {
                open.append(index)
            } else if categories.contains(.closePunctuation), let start = open.popLast() {
                pairs.append((start, index))
            }
        }
        return pairs
    }

    /// The package's phrases the name's text brings into the line outside a pair of the package's own marks.
    func exposed() -> [String] {
        var found: [String] = []
        for phrase in Self.phrases where matches(phrase).contains(where: exposes) {
            found.append(phrase)
        }
        for opener in Self.openers where matches(opener).contains(where: { range in
            // "You" opens a sentence whatever follows it (ruling G5): "You also sent 2.1 MB to GitHub.".
            startsSentence(at: range.lowerBound) && (opener == "you" || followsAsOpener(range.upperBound))
                && exposes(range)
        }) {
            found.append(opener)
        }
        for start in Self.phraseStarts where matches(start).contains(where: { range in
            startsSentence(at: range.lowerBound) && exposes(range)
        }) {
            found.append(start)
        }
        return found
    }

    /// Whether a character of the name that is white space stands where no pair of the package's marks encloses it:
    /// in the plain reading a name of more than one word is always enclosed (ruling G2).
    func exposesWhiteSpace() -> Bool {
        characters.indices.contains { index in
            inName[index] && !sheltered[index] && characters[index].unicodeScalars.first?.properties
                .isWhitespace == true
        }
    }

    /// Whether a folded range holds a character of the name that no pair of the package's marks encloses.
    func exposes(_ range: Range<Int>) -> Bool {
        range.contains { inName[owners[$0]] && !sheltered[owners[$0]] }
    }

    /// Where a phrase stands in the folded line as whole words.
    func matches(_ phrase: String) -> [Range<Int>] {
        let wanted = Array(phrase.unicodeScalars)
        guard wanted.count <= folded.count else { return [] }
        return (0 ... folded.count - wanted.count).compactMap { start in
            let end = start + wanted.count
            guard folded[start ..< end].elementsEqual(wanted),
                  start == 0 || !Self.isWordScalar(folded[start - 1]),
                  end == folded.count || !Self.isWordScalar(folded[end])
            else { return nil }
            return start ..< end
        }
    }

    /// Whether a folded position starts a sentence or a clause: the line's start, or white space after one of `ends`.
    func startsSentence(at start: Int) -> Bool {
        var index = start - 1
        guard index >= 0 else { return true }
        guard folded[index] == " " else { return false }
        while index >= 0, folded[index] == " " {
            index -= 1
        }
        return index >= 0 && Self.ends.contains(folded[index])
    }

    /// Whether what follows an opener word, past white space, is not a letter, or is one of `verbs`.
    func followsAsOpener(_ end: Int) -> Bool {
        var index = end
        while index < folded.count, folded[index] == " " {
            index += 1
        }
        guard index < folded.count, folded[index].properties.isAlphabetic else { return true }
        var word = String.UnicodeScalarView()
        while index < folded.count, Self.isWordScalar(folded[index]) {
            word.append(folded[index])
            index += 1
        }
        return Self.verbs.contains(String(word))
    }

    /// A character's scalars with every format character taken out (the two joiners, ruling G3, and the isolates
    /// around a name: none draws anything, so none separates a sentence's start from its first word), compatibility
    /// forms folded and in lower case; an ASCII character without Foundation.
    static func fold(_ character: Character) -> [Unicode.Scalar] {
        if character.isASCII, let scalar = character.unicodeScalars.first {
            guard scalar.properties.isUppercase else { return [scalar] }
            return Array(String(scalar).lowercased().unicodeScalars)
        }
        let visible = String(String.UnicodeScalarView(character.unicodeScalars.filter { scalar in
            scalar.properties.generalCategory != .format
        }))
        return Array(visible.precomposedStringWithCompatibilityMapping.lowercased().unicodeScalars)
    }

    static func isWordScalar(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isAlphabetic || scalar.properties.numericType != nil
    }

    /// Where `shown` stands in `line`, as ranges of characters.
    static func occurrences(of shown: String, in line: String) -> [Range<Int>] {
        let wanted = Array(shown)
        let characters = Array(line)
        guard !wanted.isEmpty, wanted.count <= characters.count else { return [] }
        return (0 ... characters.count - wanted.count).compactMap { start in
            characters[start ..< start + wanted.count].elementsEqual(wanted) ? start ..< start + wanted.count : nil
        }
    }
}
