// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The help window's content (M6-04, docs/engineering/views.md §21.3): the list of pages at the side, and the page that
/// is chosen beside it, under a toolbar with the window's name.
///
/// It is made as the main window is: a `NavigationSplitView` with a list of the system's, no button that hides it, and
/// the name drawn in the design system's type while the window keeps it for the Window menu and VoiceOver. It asks for
/// no size of its own: how small the window can be made is the window's to say (`HelpLayout.minimumSize`), with its
/// toolbar in it. No key does anything in it but what the system's list and text do with one: the keys that scroll the
/// page are the window's own (`HelpWindow`, in `App/`).
public struct HelpWindowView<Subject: Hashable & Sendable>: View {
    private let content: HelpContent<Subject>
    @Binding private var selection: Subject
    @Environment(\.sightDemoNotice) private var demoNotice
    private let openDownloadPage: @MainActor () -> Void

    /// Makes the content, with the page that is shown and what the button on a page does.
    public init(
        _ content: HelpContent<Subject>,
        selection: Binding<Subject>,
        openDownloadPage: @escaping @MainActor () -> Void
    ) {
        self.content = content
        _selection = selection
        self.openDownloadPage = openDownloadPage
    }

    public var body: some View {
        NavigationSplitView {
            SidebarList(name: content.listName, selection: shown) {
                HelpListRows(content: content, shown: shown.wrappedValue)
            }
            .toolbar(removing: .sidebarToggle)
            // The last of them, as in the main window: what stands outside it keeps the width from the split view.
            .navigationSplitViewColumnWidth(HelpLayout.sidebarWidth)
        } detail: {
            WindowContentArea {
                if let page = content.page(selection) {
                    HelpArticleView(article: page.article, openDownloadPage: openDownloadPage)
                        // Another page is another view, so it begins at its top.
                        .id(page.id)
                }
            }
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    WindowTitle(content.title, subtitle: demoNotice)
                }
                .sharedBackgroundVisibility(.hidden)
            }
            .toolbar(removing: .title)
            .toolbarBackground(SightColor.surface0, for: .windowToolbar)
            .toolbarBackgroundVisibility(.visible, for: .windowToolbar)
            .navigationTitle(content.title)
        }
    }

    /// The page the list has selected: the one that is shown, also where the one asked for is not there.
    private var shown: Binding<Subject> {
        Binding {
            content.page(selection)?.id ?? selection
        } set: { subject in
            selection = subject
        }
    }
}

/// What the list at the side has: what the help is, the pages, and who makes Sight. The sentences are rows as well, so
/// they scroll with the pages and never take room from them. They can't be selected.
struct HelpListRows<Subject: Hashable & Sendable>: View {
    let content: HelpContent<Subject>
    let shown: Subject

    var body: some View {
        note(content.introduction, probe: "introduction")
        ForEach(content.pages) { page in
            SidebarRow(title: page.article.title, isSelected: page.id == shown)
                .frameProbe("list.\(page.id)")
                .tag(page.id)
                .listRowInsets(EdgeInsets())
        }
        note([content.credit], probe: "credit")
            .padding(.top, HelpLayout.noteInsets.bottom)
    }

    private func note(_ sentences: [String], probe: String) -> some View {
        VStack(alignment: .leading, spacing: HelpLayout.noteSpacing) {
            ForEach(sentences.indices, id: \.self) { index in
                Text(verbatim: sentences[index])
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink2)
                    // The sidebar style cuts what stands in a row to one line, unless a row says otherwise.
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(HelpLayout.noteInsets)
        .frameProbe(probe)
        .listRowInsets(EdgeInsets())
        .selectionDisabled()
    }
}
