// SPDX-License-Identifier: Apache-2.0

import CoreText
import Foundation
@testable import SightUI
import SwiftUI
import Testing

/// How a name is cut to its room in the hold prompt (views.md §12.13): by how wide and how high it is drawn, never by
/// how many letters it has, and always so that it shows.
@MainActor
struct HoldNameFitTests {
    /// The types the prompt sets a name in, but the pause's, whose room is small.
    private nonisolated static let styles: [TypeStyle] = [.title, .body, .caption, .dataSmall]

    private static let ellipsis = "\u{2026}"

    private func fit(_ style: TypeStyle) -> HoldNameFit {
        HoldNameFit(width: HoldLayout.nameWidth(style), lineHeight: style.lineHeight)
    }

    /// The system's font at a type's size, at the weight of a name.
    private func font(_ style: TypeStyle) throws -> CTFont {
        try #require(CTFontCreateUIFontForLanguage(.emphasizedSystem, style.size, nil))
    }

    private func line(_ name: String, _ font: CTFont) -> CTLine {
        let key = NSAttributedString.Key(kCTFontAttributeName as String)
        return CTLineCreateWithAttributedString(NSAttributedString(string: name, attributes: [key: font]))
    }

    /// Whether the name takes no more than its room: its width, and the lines above and below it left alone, but for
    /// half a stroke.
    private func fits(_ name: String, _ style: TypeStyle) throws -> Bool {
        let font = try font(style), line = line(name, font)
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        return CTLineGetTypographicBounds(line, nil, nil, nil) <= HoldLayout.nameWidth(style)
            && ink.maxY <= style.lineHeight + 1 && -ink.minY <= style.lineHeight - CTFontGetCapHeight(font) + 1
    }

    // MARK: What stays whole

    @Test(arguments: [
        "Claude Code", "curl", "a-project-with-its-name-of-40-characters", "Nothing leaves Keep stopped is the one t",
    ])
    func `forty usual letters are whole in the sentence and in the small type`(name: String) throws {
        for style in [TypeStyle.title, .caption] {
            #expect(try fit(style).cut(name, font: font(style)) == nil, "\(style)")
        }
    }

    /// Words with marks above and below, and letters that join over each other, of scripts that need both.
    @Test(arguments: [
        "Nguyễn Huệ ở Huế", "שָּׁלוֹם שִׂמְחָה", "مُحَمَّدٌ", "น้ำที่ปู่ กรุ๊งกริ๊ง", "လျှို့ဝှက် မြို့", "ज़िंदगी ढ़ूँढ़ना", "ភាសាខ្មែរ", "한국어", "日本語", "አማርኛ",
    ])
    func `real words of every kind of script are whole`(name: String) throws {
        for style in [TypeStyle.title, .body, .caption] {
            #expect(try fit(style).cut(name, font: font(style)) == nil, "\(style)")
        }
    }

    // MARK: What is cut

    @Test(arguments: HoldPromptOutsideTextTests.names)
    func `what is drawn of a name has no more than its room, and shows that it is cut`(name: String) throws {
        for style in Self.styles {
            let shown = try fit(style).cut(name, font: font(style)) ?? name
            #expect(try fits(shown, style), "\(style): \(shown)")
            #expect((shown == name) == !shown.contains(Self.ellipsis), "\(style)")
            #expect(shown.count(where: { String($0) == Self.ellipsis }) <= 1, "\(style)")
        }
    }

    /// The rooms are too small for the names above, or the test before says nothing.
    @Test func `a name of the widest letters is cut in every type`() throws {
        for style in Self.styles {
            #expect(try fit(style).cut(HoldPromptOutsideTextTests.names[0], font: font(style)) != nil, "\(style)")
        }
    }

    /// As a file's name in Finder: how it begins and how it ends both stay, as much as there is room for.
    @Test func `a name that is too wide is cut in its middle`() throws {
        let name = "Alpha Beta Gamma Delta Epsilon Zeta Eta Theta Iota Kappa Lambda Mu Nu Xi Omicron Pi"
        let shown = try #require(fit(.body).cut(name, font: font(.body)))
        let ends = shown.components(separatedBy: Self.ellipsis)
        try #require(ends.count == 2)
        #expect(name.hasPrefix(ends[0]) && name.hasSuffix(ends[1]))
        #expect(ends[0].hasPrefix("Alpha Beta") && ends[1].hasSuffix("Omicron Pi"))
        #expect(!ends[0].hasSuffix(" ") && !ends[1].hasPrefix(" "), "no space stands beside the ellipsis")
        let width = try CTLineGetTypographicBounds(line(shown, font(.body)), nil, nil, nil)
        #expect(width > HoldLayout.nameWidth(.body) - 20, "it has the room there is")
    }

    /// `SightExplain` has cut it there already, and one name has one ellipsis.
    @Test func `a name that ends in an ellipsis is cut at its end again`() throws {
        let name = String(repeating: "Wide ", count: 20) + "one" + Self.ellipsis
        let shown = try #require(fit(.body).cut(name, font: font(.body)))
        #expect(shown.hasSuffix(Self.ellipsis) && name.hasPrefix(shown.dropLast()))
        #expect(shown.count(where: { String($0) == Self.ellipsis }) == 1)
    }

    /// The marks that keep a name's direction to itself (views.md §12.2) stay around what is left of it.
    @Test func `a cut name keeps its isolate`() throws {
        let name = "\u{2068}" + String(repeating: "\u{1242B}", count: 40) + "\u{2069}"
        let shown = try #require(fit(.title).cut(name, font: font(.title)))
        #expect(shown.first == "\u{2068}" && shown.last == "\u{2069}" && shown.count < name.count)
        #expect(shown.contains(Self.ellipsis))
    }

    /// Letters with no mark at all can climb as they join, each a little higher than the last. The name ends before the
    /// first that leaves the line.
    @Test func `a name whose letters climb out of the line ends before they do`() throws {
        let name = String(repeating: "\u{62D}", count: 40)
        for style in [TypeStyle.title, .body, .caption] {
            try #require(try !fits(name, style), "\(style): the font draws them on one line, so this says nothing")
            let shown = try #require(fit(style).cut(name, font: font(style)))
            #expect(shown.hasSuffix(Self.ellipsis) && shown.count < 20, "\(style)")
        }
    }

    /// One letter that is taller than a line leaves no name to draw, and the ellipsis says that there is one.
    @Test func `a name of letters that no line has room for is an ellipsis`() throws {
        #expect(try fit(.title).cut(String(repeating: "\u{12031}", count: 3), font: font(.title)) == Self.ellipsis)
    }

    // MARK: In a text

    /// Only names are cut: the words around them are the product's own.
    @Test func `the words around a name are left as they are`() throws {
        let words = "Words of the product's own that are far wider than a name may be, and stay whole here"
        let text = ConnectionSamples.text([.words(words), .name(HoldPromptOutsideTextTests.names[0]), .words(words)])
        let font = try font(.body)
        let shown = String(fit(.body).fitted(text.text) { _ in font }.characters)
        #expect(shown.hasPrefix(words) && shown.hasSuffix(words) && shown.contains(Self.ellipsis))
    }

    @Test func `a text whose names fit is the same text`() throws {
        let text = HoldSamples.upload.sentence.text, font = try font(.title)
        #expect(fit(.title).fitted(text) { _ in font } == text)
    }

    /// The font measured is the one drawn: its size, the weight of a name, and digits all as wide as each other. Each
    /// name here is cut to its room, and what is drawn of it is as wide as the room but for a letter or two.
    @Test(arguments: ["1", "W", "i", "\u{1242B}"])
    func `a name is measured as it is drawn`(letter: String) throws {
        let name = String(repeating: letter, count: 200)
        for (style, type) in [(ActivityCellText.Style.title, TypeStyle.title), (.body, .body), (.caption, .caption)] {
            let text = ConnectionSamples.text([.name(name)], style)
            let view = HoldWords(text, in: type).sightType(type).fixedSize().frameProbe("name")
            let width = try #require(WindowCheck.rects(of: view)["name"]).width
            let one = Text(ConnectionSamples.text([.name(letter)], style).text).sightType(type).fixedSize()
            let step = try #require(WindowCheck.rects(of: one.frameProbe("one"))["one"]).width
            let room = HoldLayout.nameWidth(type)
            #expect(width <= room + 0.5 && width > room - 2 * step, "\(style): \(width) of \(room)")
        }
    }
}
