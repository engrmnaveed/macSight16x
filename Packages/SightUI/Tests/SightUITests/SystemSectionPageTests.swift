// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import Testing

/// Which page the System section draws (views.md §11.6): the one the route names, from its own model, and the empty
/// content area while that model has not come, never the other page's.
@MainActor
struct SystemSectionPageTests {
    static let overview = SystemSamples.overview()
    static let detail = CPUDetailSamples.detail()

    @Test func `the route names the page, drawn from its own model`() {
        #expect(SystemSectionView.page(route: .overview, overview: Self.overview, cpuDetail: Self.detail)
            == .overview(Self.overview))
        #expect(SystemSectionView.page(route: .cpu, overview: Self.overview, cpuDetail: Self.detail)
            == .cpuDetail(Self.detail))
    }

    /// The CPU detail opened before its first model is the empty content area for that moment, not the overview; and
    /// the overview before its first is the same, not the CPU detail.
    @Test func `a page without its model yet is the empty content area, never the other page`() {
        #expect(SystemSectionView.page(route: .cpu, overview: Self.overview, cpuDetail: nil) == .placeholder)
        #expect(SystemSectionView.page(route: .overview, overview: nil, cpuDetail: Self.detail) == .placeholder)
        #expect(SystemSectionView.page(route: .overview, overview: nil, cpuDetail: nil) == .placeholder)
        #expect(SystemSectionView.page(route: .cpu, overview: nil, cpuDetail: nil) == .placeholder)
    }
}
