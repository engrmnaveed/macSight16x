// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

/// What the help window draws, against the pages it is made from (docs/engineering/views.md §21.3): all of their words,
/// and nothing that is not theirs. And the samples of the pictures say only what the help says.
@Suite(.hangCeiling)
struct HelpContentTests {
    private static let help = HelpPagesTests.help
    private static let drawn = HelpContent(help)

    // MARK: Nothing lost, nothing added

    /// Every text of a page as the help has it, a row's name and what is said of it as two.
    private static func texts(_ page: HelpPage) -> [String] {
        [page.title, page.summary] + page.sections.flatMap { section in
            [section.heading].compactMap(\.self) + section.blocks.flatMap { block -> [String] in
                switch block {
                case let .text(words), let .place(words): [words]
                case let .row(name, text): [name, text]
                case .openDownloadPage: [UpdateAction.openDownloadPage.title]
                }
            }
        }
    }

    /// Every text of a page as it is drawn, from the top.
    private static func texts(_ article: HelpArticle) -> [String] {
        [article.title, article.summary] + article.sections.flatMap { section in
            [section.heading].compactMap(\.self) + section.blocks.flatMap { block -> [String] in
                switch block {
                case let .text(words), let .place(words), let .openDownloadPage(words): [words]
                case let .rows(rows): rows.flatMap { [$0.name, $0.text] }
                }
            }
        }
    }

    @Test func `every word of the help is drawn, in its order`() {
        #expect(Self.drawn.title == HelpPages.title)
        #expect(Self.drawn.listName == "Pages")
        #expect(Self.drawn.introduction == Self.help.introduction)
        #expect(Self.drawn.credit == Self.help.credit)
        #expect(Self.drawn.pages.map(\.id) == Self.help.pages.map(\.id))
        for (page, drawn) in zip(Self.help.pages, Self.drawn.pages) {
            #expect(Self.texts(page) == Self.texts(drawn.article), "\(page.title)")
        }
    }

    /// Rows that follow one another are one table: the meter's four, the times things are kept, and the two choices of
    /// the uninstall.
    @Test func `rows that follow one another are drawn as one table`() {
        let tables = Self.drawn.pages.map { page in
            page.article.sections.flatMap(\.blocks).compactMap { block -> Int? in
                guard case let .rows(rows) = block else { return nil }
                return rows.count
            }
        }
        #expect(tables == [[], [4], [], [], [], [5], [2]])
    }

    // MARK: The samples

    /// Each sample leaves words out, and has no word, no order and no heading that the page has not.
    @Test func `a picture of the help says only what the help says`() throws {
        let samples = HelpSamples.content
        #expect(samples.title == Self.drawn.title && samples.listName == Self.drawn.listName)
        #expect(samples.introduction == Self.drawn.introduction && samples.credit == Self.drawn.credit)
        #expect(samples.pages.count == Self.drawn.pages.count)
        for (sample, page) in zip(samples.pages.map(\.article), Self.drawn.pages.map(\.article)) {
            #expect(sample.title == page.title && sample.summary == page.summary)
            var left = page.sections[...]
            for section in sample.sections {
                let note = Comment(rawValue: "\(page.title): \(section.heading ?? "its beginning")")
                let index = try #require(left.firstIndex { $0.heading == section.heading }, note)
                #expect(Self.isPart(Self.rows(section), of: Self.rows(left[index])), note)
                left = left[(index + 1)...]
            }
        }
    }

    /// The blocks of a section, each row of a table by itself.
    private static func rows(_ section: HelpArticle.Section) -> [HelpArticle.Block] {
        section.blocks.flatMap { block in
            guard case let .rows(rows) = block else { return [block] }
            return rows.map { .rows([$0]) }
        }
    }

    /// Whether some blocks are all among others, in the same order.
    private static func isPart(_ some: [HelpArticle.Block], of all: [HelpArticle.Block]) -> Bool {
        var left = some[...]
        for block in all where block == left.first {
            left.removeFirst()
        }
        return left.isEmpty
    }
}
