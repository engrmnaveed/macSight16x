// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// How many marks a letter of a name may carry (views.md §12.2, "Stacked marks"). Marks do not make a line higher, so a
/// stack of them draws over the lines above and below, and a program chooses its own name.
struct SentenceNameStackTests {
    /// A word of a script, spelled with the marks it is written with.
    struct Word: Sendable, CustomTestStringConvertible {
        let script: String
        let text: String

        init(_ script: String, _ text: String) {
            self.script = script
            self.text = text
        }

        var testDescription: String {
            script
        }
    }

    /// Words of the scripts and languages whose letters carry the most marks, vowel points and tone marks included.
    static let words: [Word] = [
        Word("Vietnamese", "Nguyễn Huệ ở Huế, Ấp Đỡ"), Word("Livonian", "Rāndakēļ ȭ ǟ ȱ"), Word("Lithuanian", "ė̃ į́ ų̃"),
        Word("Yoruba", "Ọ̀ṣun Ẹ̀gbá"), Word("Navajo", "Diné Bizaad ǫ́ ą́"), Word("Pinyin", "Lǚ ǜ"),
        Word("Greek with every accent", "ᾠδῇ ᾧ ᾯ ΐ"), Word("Cyrillic", "Йогурт Ёлка а́"),
        Word("Church Slavonic", "Гдⷭ҇ь і҆́"), Word("Hebrew with points", "שָּׁלוֹם שִׂמְחָה"),
        Word("Hebrew with accents", "בְּרֵאשִׁ֖ית"), Word("Arabic with vowels", "مُحَمَّدٌ اللّٰه شِدَّةٌ"), Word("Urdu", "اُردُو"),
        Word("Syriac", "ܫܠܵܡܵܐ ܡܠܟ̈ܐ"), Word("Thaana", "ދިވެހި"), Word("N'Ko", "ߒߞߏ߫ ߟߊ߲߬"), Word("Adlam", "𞤀𞤣𞤤𞤢𞤥 𞤆𞤵𞤤𞤢𞥄"),
        Word("Devanagari", "ज़िंदगी ढ़ूँढ़ना स्त्र्यं हैं"), Word("Bengali", "দৌড় বাঁশি ঝাঁপ"), Word("Gurmukhi", "ਪੰਜਾਬੀ ਸਿੱਖਾਂ ਹੂੰ"),
        Word("Gujarati", "ગુજરાતી હૂં"), Word("Odia", "ଓଡ଼ିଆ ସ୍ତ୍ରୀ"), Word("Tamil", "தமிழ் ஸ்ரீ கௌ"), Word("Telugu", "తెలుగు స్త్రీ"),
        Word("Kannada", "ಕನ್ನಡ ಸ್ತ್ರೀ ಕೋಂ"), Word("Malayalam", "മലയാളം സ്ത്രീ"), Word("Sinhala", "සිංහල ශ්‍රී ක්ෂෝ"),
        Word("Thai", "น้ำที่ปู่ กรุ๊งกริ๊ง"), Word("Lao", "ເບື້ອງຫຼຸ້"), Word("Burmese", "လျှို့ဝှက် မြို့ မြန်မာ"),
        Word("Tibetan", "བསྒྲུབས་རྒྱུད་ཧཱུྃ་བོད་ལྗོངས"), Word("Khmer", "ស្ត្រី ប៉ុំ ភាសាខ្មែរ"), Word("Javanese", "ꦧꦱꦗꦮ ꦏꦿꦶꦁ"),
        Word("Balinese", "ᬩᬲᬩᬮᬶ ᬓ᭄ᬱᬺᬂ"), Word("Tai Tham", "ᨾᩮᩬᩥᨦ ᨠᩖ᩶ᩣ"), Word("Korean", "한국어 뷁"), Word("Japanese", "ガギグ パピプ"),
        Word("Amharic", "አማርኛ"), Word("emoji", "1\u{FE0F}\u{20E3} ❤️‍🔥 👩🏽‍💻 🏴‍☠️"),
    ]

    /// A file's name can hold a word composed or with every mark apart, so both are tried.
    @Test(arguments: words)
    func `a word of a real script is whole, composed or with its marks apart`(_ word: Word) {
        for text in [word.text, word.text.decomposedStringWithCanonicalMapping] {
            #expect(ObservedString(text).displayText == text)
            #expect(Names.observed(text).shown == "\u{2068}" + text + "\u{2069}")
        }
    }

    /// The least that keeps those words whole: one mark, accent over or accent under fewer would cut one of them.
    @Test func `no smaller number would keep them all`() {
        let rows = Self.words.flatMap { word in
            word.text.decomposedStringWithCanonicalMapping.flatMap(SentenceName.rows)
        }
        #expect(rows.map(\.count).max() == SentenceName.maximumMarksInARow)
        #expect(rows.map(\.over).max() == SentenceName.maximumMarksOver)
        #expect(rows.map(\.under).max() == SentenceName.maximumMarksUnder)
    }

    /// `letter` with marks on it.
    private static func stacked(_ letter: String, _ marks: String, times: Int = 1) -> String {
        letter + String(repeating: marks, count: times)
    }

    /// Letters that carry more, each on its own between two words.
    static let stacks: [Word] = [
        Word("twenty-nine marks", stacked("o", "\u{331}", times: 29)),
        Word("six under", stacked("o", "\u{331}\u{332}", times: 3)),
        Word("two under", stacked("o", "\u{323}\u{331}")),
        Word("one attached under and one under", stacked("o", "\u{328}\u{323}")),
        Word("three over", stacked("o", "\u{302}\u{301}\u{304}")),
        Word("two over and two under", stacked("o", "\u{302}\u{301}\u{323}\u{331}")),
        Word("the same mark twice", stacked("o", "\u{304}\u{304}")),
        Word("the same mark twice, a joiner between", stacked("o", "\u{304}\u{200D}\u{304}")),
        Word("the same mark twice, a spacing mark between", stacked("o", "\u{304}\u{903}\u{304}")),
        Word("three over, joiners between", stacked("o", "\u{302}\u{200D}\u{301}\u{200C}\u{304}")),
        Word("Thai marks by turns", stacked("ก", "\u{E47}\u{E48}", times: 3)),
        Word("the same Thai mark twice", stacked("ก", "\u{E48}\u{E48}")),
        Word("five vowels under each other", stacked("မ", "\u{103D}\u{103E}\u{102D}\u{102F}\u{1037}")),
        Word("enclosing marks", stacked("o", "\u{20DD}\u{20DE}\u{20DF}\u{20E0}\u{20E3}")),
        // Vowel signs that Unicode also has as letters. They have no width, so a row of them stands on one spot.
        Word("Arabic shadda with dammatan, as a letter", "\u{FC5E}"),
        Word("Arabic kasratan, as a letter", stacked("", "\u{FE74}", times: 4)),
        Word("Arabic small waw", stacked("", "\u{6E5}", times: 4)),
        Word("Arabic small yeh", "\u{6E6}"),
    ]

    @Test(arguments: stacks)
    func `a letter with more ends the name before it, and the ellipsis says so`(_ stack: Word) {
        #expect(Names.observed("Zoom \(stack.text)ne").shown == "Zoom\u{2026}")
        #expect(Names.observed("Zo\(stack.text)m").shown == "Zo\u{2026}")
        #expect(Names.observed(stack.text + "m").shown == nil, "a name that begins with one has nothing readable")
    }

    /// The names the review of the hold prompt drew over a host and over the sentence, each short enough to be a
    /// file's.
    @Test func `the names that drew over the prompt's other lines are cut`() {
        let marks = "\u{316}\u{317}\u{318}\u{319}\u{31C}\u{31D}"
        let every = "Zoom Helper Service".map { $0 == " " ? " " : "\($0)\(marks)" }.joined()
        let some = "Helper Z" + String(repeating: "o" + String(repeating: marks, count: 5), count: 4)
        #expect(every.utf8.count <= 255 && some.utf8.count <= 255)
        #expect(Names.observed(every).shown == nil)
        #expect(Names.observed(some).shown == "Helper Z\u{2026}")
        #expect(SentenceName(whole: ObservedString(some)).shown == "Helper Z\u{2026}", "a path at 16× too")
    }
}
