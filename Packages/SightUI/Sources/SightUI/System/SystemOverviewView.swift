// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

extension EnvironmentValues {
    /// Whether the overview scrolls when it is taller than its room. Previews and frame checks set `false` to draw
    /// every part at once, since a `ScrollView` does not render into an image (views.md §5.1).
    @Entry var systemOverviewScrolls = true

    /// The overview and CPU detail share a minute. Only tests shorten it.
    @Entry var systemRefreshInterval = Duration.seconds(60)
}

/// The System section's overview (B16, with F7's states): a panel for each metric the Mac can read, in a grid that
/// has three columns while each is wide enough and otherwise two, and from 4× a table of the apps that use the most.
///
/// It takes plain values, a `SystemOverview`, and callbacks; it reads no provider, no clock and no store. The window
/// gives its content the area under the toolbar, and this view applies the content's insets itself. The depth comes
/// from `\.sightDepth`: 1× shows the panels, 4× adds the table whose apps open to their processes, and 16× adds the
/// pid on a process's row. The CPU panel is a button that opens the CPU detail (B17), when the caller gives
/// `onOpenCPU`;
/// no other panel is one. Nothing animates, so Reduce Motion has nothing to turn off.
///
/// Where a chart has a break, a sentence under the grid says what a break is, once for the whole view; each chart's
/// caption ("Recorded since 9:14 AM") is under its own chart, or once under the grid where every chart that has one
/// says
/// the same.
public struct SystemOverviewView: View {
    private let overview: SystemOverview
    private let onOpenCPU: (@MainActor () -> Void)?
    private let onTurnOnProtection: (@MainActor () -> Void)?
    private let onRefresh: (@MainActor () -> Void)?

    /// How often the view asks for its words to be worked out again while it is shown: at least once a minute
    /// (M1-13's review of chart history). What a chart says about a source that has stopped, or a break that has
    /// lasted longer, depends on the time as well as on new readings, so it must not wait for a reading.
    @Environment(\.systemRefreshInterval) private var refreshInterval

    @State private var open: Set<ProcessList.RowID>

    @Environment(\.sightDepth) private var depth
    @Environment(\.sightFormatter) private var formatter
    @Environment(\.systemOverviewScrolls) private var scrolls

    /// Makes the overview.
    ///
    /// - Parameters:
    ///   - overview: What to show: the panels, the table, the notices, the moment and the range.
    ///   - open: The apps of the table that start open, for previews; the person opens and closes them after.
    ///   - onOpenCPU: Opens the CPU detail (B17). Without it the CPU panel is not a button.
    ///   - onTurnOnProtection: What "Turn on" does in the notice that protection is off. Without it the notice has no
    ///     button.
    ///   - onRefresh: Called once a minute while the view is shown, so the feed can publish an overview with a newer
    ///     moment and its notes worked out again, even when nothing new was read. The view reads no clock itself.
    public init(
        _ overview: SystemOverview,
        open: Set<ProcessList.RowID> = [],
        onOpenCPU: (@MainActor () -> Void)? = nil,
        onTurnOnProtection: (@MainActor () -> Void)? = nil,
        onRefresh: (@MainActor () -> Void)? = nil
    ) {
        self.overview = overview
        self.onOpenCPU = onOpenCPU
        self.onTurnOnProtection = onTurnOnProtection
        self.onRefresh = onRefresh
        _open = State(initialValue: open)
    }

    public var body: some View {
        let panels = SystemPanelModel.all(in: overview, formatter: formatter)
        let captions = SystemPanelModel.captions(of: panels)
        let table = depth >= .detail ? overview.topUsers : nil
        let content = VStack(alignment: .leading, spacing: SystemLayout.gridGap) {
            ForEach(Array(overview.notices.enumerated()), id: \.offset) { _, notice in
                SystemNoticeView(notice: notice, onTurnOn: onTurnOnProtection)
            }
            SystemGrid {
                ForEach(panels) { panel in
                    SystemPanelView(
                        model: panel,
                        range: overview.range,
                        window: overview.window,
                        caption: captions.own[panel.id],
                        onOpen: panel.opensDetail ? onOpenCPU : nil
                    )
                    .systemGridRole(.panel)
                }
                if let table {
                    SystemTableView(
                        model: SystemTableModel(table, formatter: formatter),
                        depth: depth,
                        open: $open
                    )
                    .systemGridRole(.table)
                }
            }
            .frameProbe("grid")
            if overview.isCollecting || captions.shared != nil || panels.contains(where: \.hasBreaks)
                || panels.contains(where: \.isUndocumented)
            {
                underTheGrid(panels: panels, sharedCaption: captions.shared)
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
            await SystemRefresh.every(refreshInterval, perform: onRefresh)
        }
    }

    /// What is said once for the whole view: that nothing has been recorded yet, a caption every chart shares, what a
    /// break is, and that some figures come from parts of macOS Apple does not document (`docs/decisions.md` #42).
    private func underTheGrid(panels: [SystemPanelModel], sharedCaption: String?) -> some View {
        VStack(alignment: .leading, spacing: SightSpacing.space2) {
            if overview.isCollecting {
                Text(verbatim: SystemText.collecting)
                    .sightType(.body)
                    .foregroundStyle(SightColor.ink)
                    .frameProbe("collecting")
            }
            if let sharedCaption {
                Text(verbatim: sharedCaption)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink3)
                    .frameProbe("sharedCaption")
            }
            if panels.contains(where: \.hasBreaks) {
                Text(verbatim: ChartNote.breakExplanation)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink3)
                    .frameProbe("breakExplanation")
            }
            if panels.contains(where: \.isUndocumented) {
                Text(verbatim: SystemText.undocumentedParts)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink3)
                    .frameProbe("undocumentedParts")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
