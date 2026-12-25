// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// A page of the help beside the list: its title with a line under it, and its sections, in one part that scrolls.
///
/// Nothing on the page stands outside that part. The split view asks a page for its least size at no width, where a
/// sentence that wraps is hundreds of points high, and would make the window's content that high. What scrolls answers
/// that it needs none (`HelpWindowTests`).
struct HelpArticleView: View {
    let article: HelpArticle
    /// Whether the page is drawn at its own height, with nothing that scrolls: for images, which draw nothing of what
    /// is in a scroll view, and for the tests of what is read (docs/engineering/views.md §5.4).
    var isWhole = false
    let openDownloadPage: @MainActor () -> Void

    var body: some View {
        if isWhole {
            page
        } else {
            ScrollView(.vertical) { page }
                // A page that goes on past the window's edge says so as it opens, where macOS hides scroll bars.
                .scrollIndicatorsFlash(onAppear: true)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
                .frameProbe("scrolls")
        }
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: HelpLayout.sectionSpacing) {
            VStack(alignment: .leading, spacing: HelpLayout.titleSpacing) {
                HelpText(words: article.title, type: .title, heading: .h1)
                    .frameProbe("page.title")
                HelpText(words: article.summary, ink: SightColor.ink2)
                    .frameProbe("page.summary")
            }
            ForEach(article.sections.indices, id: \.self) { index in
                HelpSectionView(
                    section: article.sections[index], probe: "section.\(index)", openDownloadPage: openDownloadPage
                )
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
        .frame(maxWidth: HelpLayout.textWidth, alignment: .leading)
        .padding(HelpLayout.contentInsets)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frameProbe("page")
    }
}

/// A part of a page: its heading, and what is under it.
private struct HelpSectionView: View {
    let section: HelpArticle.Section
    /// What the frame checks call the section.
    let probe: String
    let openDownloadPage: @MainActor () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: HelpLayout.blockSpacing) {
            if let heading = section.heading {
                HelpText(words: heading, type: .heading, heading: .h2)
                    .frameProbe("\(probe).heading")
            }
            ForEach(section.blocks.indices, id: \.self) { index in
                block(section.blocks[index])
                    .frameProbe("\(probe).\(index)")
            }
        }
    }

    @ViewBuilder private func block(_ block: HelpArticle.Block) -> some View {
        switch block {
        case let .text(words):
            HelpText(words: words)
        case let .rows(rows):
            HelpTable(rows: rows)
        case let .place(path):
            HelpText(words: path, type: .data)
        case let .openDownloadPage(words):
            Button(words, action: openDownloadPage)
                .buttonStyle(.sightPlain)
                .fixedSize()
        }
    }
}

/// One text of a page, read as one element. A text that can be selected comes out of SwiftUI as two of them, one in the
/// other, and as no heading whatever was said of it (seen on macOS 27.2). So what is read of it is said here anew.
private struct HelpText: View {
    let words: String
    var type = TypeStyle.body
    var ink = SightColor.ink
    /// How deep the heading is, or `nil` for a text that is none.
    var heading: AccessibilityHeadingLevel?

    var body: some View {
        let text = Text(verbatim: words)
            .sightType(type)
            .foregroundStyle(ink)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(words)
        if let heading {
            text.accessibilityAddTraits(.isHeader).accessibilityHeading(heading)
        } else {
            text.accessibilityAddTraits(.isStaticText)
        }
    }
}

/// A table of names in a card, what is to say of each under it.
private struct HelpTable: View {
    let rows: [HelpArticle.Row]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows.indices, id: \.self) { index in
                row(rows[index])
                    .overlay(alignment: .top) {
                        if index > 0 {
                            HairlineDivider()
                        }
                    }
            }
        }
        .systemCard()
    }

    /// Read as one element: the name, and what is said of it.
    private func row(_ row: HelpArticle.Row) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: row.name)
                .sightType(.control)
                .foregroundStyle(SightColor.ink)
            Text(verbatim: row.text)
                .sightType(.body)
                .foregroundStyle(SightColor.ink2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(row.name)
        .accessibilityValue(row.text)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(HelpLayout.rowInsets)
    }
}
