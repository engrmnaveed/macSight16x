// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightUI

public extension HelpContent where Subject == HelpPage.Subject {
    /// What the help window draws of the pages of a copy of Sight: every one of them, and every sentence.
    init(_ help: HelpPages) {
        self.init(
            title: HelpPages.title,
            listName: HelpPages.listName,
            introduction: help.introduction,
            pages: help.pages.map { Page(id: $0.id, article: HelpArticle($0)) },
            credit: help.credit
        )
    }
}

private extension HelpArticle {
    init(_ page: HelpPage) {
        self.init(title: page.title, summary: page.summary, sections: page.sections.map { section in
            Section(heading: section.heading, blocks: Self.blocks(section.blocks))
        })
    }

    /// The blocks as they are, but for rows that follow one another, which are one table.
    static func blocks(_ blocks: [HelpBlock]) -> [Block] {
        blocks.reduce(into: []) { drawn, block in
            switch block {
            case let .text(words): drawn.append(.text(words))
            case let .row(name, text):
                let row = Row(name: name, text: text)
                if case let .rows(before) = drawn.last {
                    drawn[drawn.count - 1] = .rows(before + [row])
                } else {
                    drawn.append(.rows([row]))
                }
            case let .place(path): drawn.append(.place(path))
            case .openDownloadPage: drawn.append(.openDownloadPage(UpdateAction.openDownloadPage.title))
            }
        }
    }
}
