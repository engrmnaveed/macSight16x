// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The CPU detail (B17), System's second page: usage now with its user and system time, the load averages and the
/// uptime; each core's bar; a history chart of user and system time with its peak named; and from 4× the apps that use
/// the most CPU, opening to their processes, with the pid on a process's row from 16×.
///
/// It takes plain values, a `CPUDetail`, and callbacks; it reads no provider, no clock and no store. The window gives
/// its content the area under the toolbar and this view applies the content's insets itself; the title ("CPU"), the
/// back button and the range control are the window's (`MainWindowToolbar`), so the range is the one the overview
/// shares. The depth comes from `\.sightDepth`. Nothing animates, so Reduce Motion has nothing to turn off: the
/// frame's 200 ms ease on the bars is left out (views.md §10).
public struct CPUDetailView: View {
    private let detail: CPUDetail
    private let onBack: (@MainActor () -> Void)?
    private let onRefresh: (@MainActor () -> Void)?

    @State private var open: Set<ProcessList.RowID>
    @FocusState private var hasFocus: Bool

    @Environment(\.sightDepth) private var depth
    @Environment(\.sightFormatter) private var formatter
    @Environment(\.systemOverviewScrolls) private var scrolls

    /// Makes the detail.
    ///
    /// - Parameters:
    ///   - detail: What to show: the figures, the cores, the chart, the top users, the moment and the range.
    ///   - open: The apps of the table that start open, for previews; the person opens and closes them after.
    ///   - onBack: Returns to System's overview. The toolbar's back button, which answers Command-[, is the visible
    ///     way back; this adds Escape, for a person at the keyboard, and the page takes the keyboard's focus when it
    ///     opens so the key reaches it. Without it Escape does nothing here and the page takes no focus.
    ///   - onRefresh: Called once a minute while the view is shown (`SystemOverviewView.refreshInterval`), so the feed
    ///     can publish the detail with a newer moment and its notes worked out again, even when nothing new was read.
    ///     The view reads no clock itself.
    public init(
        _ detail: CPUDetail,
        open: Set<ProcessList.RowID> = [],
        onBack: (@MainActor () -> Void)? = nil,
        onRefresh: (@MainActor () -> Void)? = nil
    ) {
        self.detail = detail
        self.onBack = onBack
        self.onRefresh = onRefresh
        _open = State(initialValue: open)
    }

    public var body: some View {
        let model = CPUDetailModel(detail, formatter: formatter)
        let content = VStack(alignment: .leading, spacing: CPUDetailLayout.sectionGap) {
            // The cards of a row are as tall as each other (B17: `align-items: stretch`).
            HStack(alignment: .top, spacing: CPUDetailLayout.sectionGap) {
                CPUDetailNowView(model: model)
                CPUDetailCoresView(model: model)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frameProbe("top")
            CPUDetailHistoryView(model: model)
            if depth >= .detail, let table = model.table {
                SystemTableView(model: table, depth: depth, open: $open)
                    // As tall as its rows, not the room left in the window.
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(WindowLayout.contentInsets)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        Group {
            if scrolls {
                ScrollView(.vertical) { content }
                    .scrollBounceBehavior(.basedOnSize)
            } else {
                content
            }
        }
        .task(id: onRefresh != nil) {
            guard let onRefresh else { return }
            await SystemRefresh.every(SystemOverviewView.refreshInterval, perform: onRefresh)
        }
        // Escape goes back, only when there is somewhere to go: with no callback the key is left alone. Escape reaches
        // only a page that holds the keyboard's focus, so something in the page takes it when the page opens, whatever
        // opened it. That something is an empty background, not the page: the focus ring is turned off through the
        // environment, so turning it off on the page would turn it off for every control inside the page too.
        .background {
            Color.clear
                .focusable(onBack != nil, interactions: .edit)
                .focusEffectDisabled()
                .focused($hasFocus)
        }
        .onAppear { hasFocus = onBack != nil }
        .onExitCommand(perform: onBack)
    }
}
