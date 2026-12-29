// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The main window's content (screen-spec B; B16, B17, X2): the sidebar of built sections, and the current section's
/// content under the toolbar, which the app passes in.
///
/// A `NavigationSplitView`: the sidebar is fixed at `size-sidebar` with no button to hide it, and the detail is the
/// content area on `surface-0` with the toolbar's items (`MainWindowToolbar`). The section's depth reaches its
/// content through `\.sightDepth`. The page's title and the subtitle become the window's title and subtitle, which
/// the window lists and VoiceOver reads; Sight draws them in the toolbar itself, in the design system's type, so the
/// system's own title is removed. In demo mode the app passes the copy guide's notice as the subtitle, so sample data
/// is never taken for this Mac's. Nothing here depends on how the window hosts it (views.md §7).
///
/// It asks for no size of its own. How small the window can be made is the window's to say
/// (`WindowLayout.minimumSize`), with its toolbar in it, and here only the room under the toolbar is known.
public struct MainWindowView<Detail: View>: View {
    @Bindable private var state: MainWindowState
    private let subtitle: String?
    private let detail: (MainSection) -> Detail

    /// Makes the window's content.
    ///
    /// - Parameters:
    ///   - state: The section, depths, range and route, kept by the app for the run.
    ///   - subtitle: The line under the title, or `nil` for none: the demo mode notice in demo mode.
    ///   - detail: A section's content, laid out in the area under the toolbar.
    public init(
        state: MainWindowState,
        subtitle: String? = nil,
        @ViewBuilder detail: @escaping (MainSection) -> Detail
    ) {
        self.state = state
        self.subtitle = subtitle
        self.detail = detail
    }

    public var body: some View {
        NavigationSplitView {
            WindowSidebar(sections: state.sections, selection: section)
                .toolbar(removing: .sidebarToggle)
                // The last of them: what stands outside it keeps the width from the split view (views.md §7.1).
                .navigationSplitViewColumnWidth(WindowLayout.sidebarWidth)
        } detail: {
            WindowContentArea {
                detail(state.section)
            }
            .environment(\.sightDepth, state.depth)
            .toolbar {
                MainWindowToolbar(state: state, subtitle: subtitle)
            }
            .toolbar(removing: .title)
            .toolbarBackground(SightColor.surface0, for: .windowToolbar)
            .toolbarBackgroundVisibility(.visible, for: .windowToolbar)
            .navigationTitle(state.title)
            .navigationSubtitle(subtitle ?? "")
        }
    }

    /// The sidebar's selection, set through the state so only a section it offers is selected.
    private var section: Binding<MainSection> {
        Binding {
            state.section
        } set: { section in
            state.select(section)
        }
    }
}
