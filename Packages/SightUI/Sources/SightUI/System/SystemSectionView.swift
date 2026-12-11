// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The System section's content in the main window (B16, B17): the page the window's route names, the overview or the
/// CPU detail, drawn from the feed's model of that page, and the empty content area while there is none yet
/// (views.md §11.6).
///
/// It never draws the other page's model in place of the one asked for, so the CPU detail opened from the overview
/// shows the empty content area for the moment its first model takes, not the overview. The overview's CPU panel is a
/// button that opens the CPU detail (`onOpenCPU`); the CPU detail goes back on Escape (`onBack`), as the toolbar's
/// back button and Command-[ do. Both pages ask for a newer model once a minute (`onRefresh`). The range and the depth
/// are the section's, kept by the window's state, so both pages share them. It reads no provider, no clock and no
/// store.
public struct SystemSectionView: View {
    /// What the section draws: one page from its own model, or nothing yet.
    enum Page: Equatable {
        case overview(SystemOverview)
        case cpuDetail(CPUDetail)
        case placeholder
    }

    private let page: Page
    private let onOpenCPU: @MainActor () -> Void
    private let onBack: @MainActor () -> Void
    private let onRefresh: @MainActor () -> Void

    /// Makes the section's content.
    ///
    /// - Parameters:
    ///   - route: The page the window shows.
    ///   - overview: The feed's last overview, or `nil` before its first.
    ///   - cpuDetail: The feed's last CPU detail, or `nil` before its first.
    ///   - onOpenCPU: Opens the CPU detail: the overview's CPU panel calls it.
    ///   - onBack: Returns to the overview: Escape on the CPU detail calls it.
    ///   - onRefresh: Asks for a newer model of the page shown, once a minute while it is shown.
    public init(
        route: SystemRoute,
        overview: SystemOverview?,
        cpuDetail: CPUDetail?,
        onOpenCPU: @escaping @MainActor () -> Void,
        onBack: @escaping @MainActor () -> Void,
        onRefresh: @escaping @MainActor () -> Void
    ) {
        page = Self.page(route: route, overview: overview, cpuDetail: cpuDetail)
        self.onOpenCPU = onOpenCPU
        self.onBack = onBack
        self.onRefresh = onRefresh
    }

    /// The page a route names, from that page's model; nothing while it has none, never the other page's.
    static func page(route: SystemRoute, overview: SystemOverview?, cpuDetail: CPUDetail?) -> Page {
        switch route {
        case .overview: overview.map(Page.overview) ?? .placeholder
        case .cpu: cpuDetail.map(Page.cpuDetail) ?? .placeholder
        }
    }

    public var body: some View {
        switch page {
        case let .overview(overview):
            SystemOverviewView(overview, onOpenCPU: onOpenCPU, onRefresh: onRefresh)
        case let .cpuDetail(detail):
            CPUDetailView(detail, onBack: onBack, onRefresh: onRefresh)
        case .placeholder:
            SectionPlaceholder()
        }
    }
}
