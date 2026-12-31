// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// As for Network (views.md §15.6), drawing the page starts its task. The limit catches a page that stops asking.
/// It leaves time for the other drawing tests that share the main actor.
@Suite(.timeLimit(.minutes(60)))
@MainActor
struct SectionRefreshTests {
    @Test func `the app asks once a minute`() {
        let environment = EnvironmentValues()
        #expect(environment.activityRefreshInterval == .seconds(60))
        #expect(environment.agentsRefreshInterval == .seconds(60))
        #expect(environment.systemRefreshInterval == .seconds(60))
    }

    /// Keep the same page on screen until it asks twice. A second rendering could start a second task.
    private func expectRepeatedRequests(
        _ page: (@escaping @MainActor () -> Void) -> some View,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async throws {
        let (requests, request) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingOldest(2))
        let size = SystemPreviewContent.first
        let view = page { request.yield() }.frame(width: size.width, height: size.height)
        let renderer = HostedProcess.renderer(of: view)
        defer { withExtendedLifetime(renderer) {} }
        try #require(renderer.cgImage != nil, sourceLocation: sourceLocation)
        var count = 0
        for await _ in requests.prefix(2) {
            count += 1
        }
        #expect(count == 2, sourceLocation: sourceLocation)
    }

    enum Activity: CaseIterable {
        case loading, changingDepth, unavailable, empty, day, veryLittle, veryMuch, offline

        @MainActor
        func page(at depth: Depth) -> ActivityPage? {
            let table = depth == .detail
            switch self {
            case .loading: return nil
            case .changingDepth: return .timeline(table ? ActivitySamples.timeline : ActivityTableSamples.timeline)
            case .unavailable: return ActivitySamples.unavailable
            case .empty: return .timeline(ActivityTimeline(lines: [], now: ActivitySamples.now, depth: depth))
            case .day: return .timeline(table ? ActivityTableSamples.timeline : ActivitySamples.timeline)
            case .veryLittle:
                let lines = ActivityStateTests.timeline(Array(ActivitySamples.lines.prefix(1)))
                return .timeline(table ? ActivityStateTests.table(1) : lines)
            case .veryMuch: return .timeline(table ? ActivityTableSamples.withEvents : ActivitySamples.longDay)
            case .offline:
                let lines = ActivityStateTests.timeline(ActivitySamples.lines, offline: true)
                return .timeline(table ? ActivityStateTests.table(4, offline: true) : lines)
            }
        }
    }

    @Test(arguments: Activity.allCases, [Depth.glance, .detail])
    func `the Activity page keeps asking`(shown: Activity, depth: Depth) async throws {
        try await expectRepeatedRequests { ask in
            ActivitySectionView(page: shown.page(at: depth), onRefresh: ask)
                .environment(\.sightDepth, depth)
                .environment(\.activityRefreshInterval, .milliseconds(5))
        }
    }

    enum Agents: CaseIterable {
        case loading, unavailable, empty, list, veryLittle, offline, crowd, emptyCrowd, noMatch
        case session, staleSession

        @MainActor
        var page: AgentsPage? {
            switch self {
            case .loading: nil
            case .unavailable: .unavailable(AgentsSamples.unavailable)
            case .empty: .list(AgentsSamples.emptyWithNotice)
            case .list, .session, .staleSession: .list(AgentsSamples.list)
            case .veryLittle: .list(AgentsSamples.veryLittle)
            case .offline: .list(AgentsSamples.offline)
            case .crowd: .crowd(AgentsSamples.crowd)
            case .emptyCrowd: .crowd(AgentsCrowd(count: "", groups: []))
            case .noMatch: .crowd(AgentsSamples.crowdNoMatch)
            }
        }

        @MainActor
        var visit: AgentSessionPage? {
            switch self {
            case .session: SessionSamples.page
            case .staleSession: SessionSamples.notReadAgain
            default: nil
            }
        }
    }

    @Test(arguments: Agents.allCases)
    func `the Agents section keeps asking`(shown: Agents) async throws {
        try await expectRepeatedRequests { ask in
            AgentsSectionView(page: shown.page, session: shown.visit, onRefresh: ask)
                .environment(\.agentsRefreshInterval, .milliseconds(5))
        }
    }

    /// Exercise both routes through the section so dropping the callback on the way to either page fails too.
    @Test(arguments: [nil as SystemPreviewContent.State?] + SystemPreviewContent.State.allCases, Depth.allCases)
    func `the overview keeps asking`(shown: SystemPreviewContent.State?, depth: Depth) async throws {
        try await expectRepeatedRequests { ask in
            SystemSectionView(
                route: .overview, overview: shown?.overview ?? SystemSamples.overview(), cpuDetail: nil,
                onOpenCPU: {}, onBack: {}, onRefresh: ask
            )
            .environment(\.sightDepth, depth)
            .environment(\.systemRefreshInterval, .milliseconds(5))
        }
    }

    @Test(arguments: [nil as CPUDetailPreviewContent.State?] + CPUDetailPreviewContent.State.allCases, Depth.allCases)
    func `the CPU detail keeps asking`(shown: CPUDetailPreviewContent.State?, depth: Depth) async throws {
        try await expectRepeatedRequests { ask in
            SystemSectionView(
                route: .cpu, overview: nil, cpuDetail: shown?.detail ?? CPUDetailSamples.detail(),
                onOpenCPU: {}, onBack: {}, onRefresh: ask
            )
            .environment(\.sightDepth, depth)
            .environment(\.systemRefreshInterval, .milliseconds(5))
        }
    }
}
