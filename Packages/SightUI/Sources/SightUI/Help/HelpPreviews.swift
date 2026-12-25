// SPDX-License-Identifier: Apache-2.0

import SwiftUI

// Previews are for debug builds: previews and tests. A release build has none.
#if DEBUG

    /// The help window's parts, for previews, the frame checks and the reference images.
    @MainActor
    enum HelpPreviewContent {
        /// A page of the samples at its own height and as wide as a window has room for.
        static func page(_ page: HelpSamples.Page, window: CGSize = HelpLayout.firstSize) -> some View {
            HelpArticleView(article: page.article, isWhole: true, openDownloadPage: {})
                .frame(width: window.width - HelpLayout.sidebarWidth)
                .background(SightColor.surface0)
        }

        /// What the list has, one under another as the system's list puts it, on `surface-0` in place of the glass. A
        /// render draws neither that list nor its glass.
        static func list<Subject>(_ content: HelpContent<Subject>, shown: Subject) -> some View {
            VStack(alignment: .leading, spacing: SightSpacing.space0_5) {
                HelpListRows(content: content, shown: shown)
            }
            .padding(.horizontal, HelpLayout.sidebarEdge)
            .frame(width: HelpLayout.sidebarWidth)
            .background(SightColor.surface0)
        }

        /// A picture of the window as it opens on a page, put together from its parts: the list, the title on a strip
        /// of the toolbar's height, and what is in sight of the page. In the app the system draws the window's buttons,
        /// the glass under the list and the toolbar.
        static func window<Subject>(
            _ content: HelpContent<Subject>, shown: Subject, size: CGSize = HelpLayout.firstSize
        ) -> some View {
            HStack(spacing: 0) {
                list(content, shown: shown)
                    .padding(.top, WindowLayout.toolbarHeight)
                    .frame(height: size.height, alignment: .top)
                    .clipped()
                    .background(SightColor.surface0)
                    .overlay(alignment: .trailing) { HairlineDivider(.vertical) }
                VStack(alignment: .leading, spacing: 0) {
                    WindowTitle(content.title, subtitle: nil)
                        .padding(.leading, WindowLayout.toolbarLeading)
                        .frame(height: WindowLayout.toolbarHeight)
                    WindowContentArea {
                        if let page = content.page(shown) {
                            HelpArticleView(article: page.article, isWhole: true, openDownloadPage: {})
                                .frame(height: size.height - WindowLayout.toolbarHeight, alignment: .top)
                                .clipped()
                        }
                    }
                }
                .background(SightColor.surface0)
            }
            .frame(width: size.width, height: size.height)
        }

        /// The window's whole content, for Xcode's canvas: a render cannot draw the split view or the toolbar.
        struct Live: View {
            @State private var page = HelpSamples.Page.shows

            var body: some View {
                HelpWindowView(HelpSamples.content, selection: $page, openDownloadPage: {})
                    .frame(width: HelpLayout.firstSize.width, height: HelpLayout.firstSize.height)
            }
        }
    }

    #Preview("Help window") {
        HelpPreviewContent.Live()
    }

    #Preview("Help, as it opens · light") {
        WindowPreviewFrame(scheme: .light) { HelpPreviewContent.window(HelpSamples.content, shown: .shows) }
    }

    #Preview("Help, the smallest · dark") {
        WindowPreviewFrame(scheme: .dark) {
            HelpPreviewContent.window(HelpSamples.content, shown: .keeps, size: HelpLayout.minimumSize)
        }
    }

    #Preview("What leaves this Mac · light") {
        WindowPreviewFrame(scheme: .light) { HelpPreviewContent.page(.leaves) }
    }
#endif
