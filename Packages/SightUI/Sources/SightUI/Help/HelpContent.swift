// SPDX-License-Identifier: Apache-2.0

/// What the help window draws, as values and whole sentences (M6-04, docs/engineering/views.md §21.3). Nothing in it is
/// observed text. `Subject` tells the pages apart, so the app can open the window on one of them.
public struct HelpContent<Subject: Hashable & Sendable>: Sendable, Hashable {
    /// A page and what it is about.
    public struct Page: Sendable, Hashable, Identifiable {
        /// Which page it is.
        public let id: Subject
        let article: HelpArticle

        /// Makes a page.
        public init(id: Subject, article: HelpArticle) {
            self.id = id
            self.article = article
        }
    }

    let title: String
    let listName: String
    let introduction: [String]
    let pages: [Page]
    let credit: String

    /// Makes the content.
    ///
    /// - Parameters:
    ///   - title: The window's name.
    ///   - listName: What VoiceOver calls the list of pages.
    ///   - introduction: The sentences over the list.
    ///   - pages: The pages, in the list's order.
    ///   - credit: What stands under the list.
    public init(title: String, listName: String, introduction: [String], pages: [Page], credit: String) {
        self.title = title
        self.listName = listName
        self.introduction = introduction
        self.pages = pages
        self.credit = credit
    }

    /// The page of a subject, or the first one where this copy of Sight has none on it.
    func page(_ subject: Subject) -> Page? {
        pages.first { $0.id == subject } ?? pages.first
    }
}

/// What one page of the help says, from its title down.
public struct HelpArticle: Sendable, Hashable {
    /// A name or a time, and what is to say of it.
    public struct Row: Sendable, Hashable {
        let name: String
        let text: String

        /// Makes the row.
        public init(name: String, text: String) {
            self.name = name
            self.text = text
        }
    }

    /// One thing in a section.
    public enum Block: Sendable, Hashable {
        /// A paragraph.
        case text(String)
        /// A table of names.
        case rows([Row])
        /// A place on this Mac, as a person reads it. It is one of Sight's own, and not for opening.
        case place(String)
        /// The button that opens the page the versions are downloaded from, with its words.
        case openDownloadPage(String)
    }

    /// A part of the page, under a heading or, at the top, under none.
    public struct Section: Sendable, Hashable {
        let heading: String?
        let blocks: [Block]

        /// Makes the section.
        public init(heading: String?, blocks: [Block]) {
            self.heading = heading
            self.blocks = blocks
        }
    }

    let title: String
    let summary: String
    let sections: [Section]

    /// Makes the page. `summary` is the line under its title.
    public init(title: String, summary: String, sections: [Section]) {
        self.title = title
        self.summary = summary
        self.sections = sections
    }
}
