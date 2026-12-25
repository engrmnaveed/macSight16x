// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// A section's page in one of its states, as the app passes it to the main window, with the window around it.
struct WindowPage: CustomTestStringConvertible, Sendable {
    let section: MainSection
    let name: String
    var depth = Depth.glance
    let content: @MainActor @Sendable () -> any View

    var testDescription: String {
        "\(section), \(name)"
    }

    /// The window's content, with this page in it.
    @MainActor var window: some View {
        let state = MainWindowState(section: .system)
        state.setDepth(depth)
        return MainWindowView(state: state) { _ in AnyView(content()) }
            .environment(\.sightFormatter, FixedRendering.formatter)
    }

    /// The area under the toolbar alone, with this page in it.
    @MainActor var area: some View {
        WindowContentArea { AnyView(content()) }
            .environment(\.sightDepth, depth)
    }
}

// MARK: - The pages

extension WindowPage {
    /// Each section in the states that differ in what stands on the page.
    static let all = activity + agents + network + now + Depth.allCases.flatMap(system)

    /// The day as the sampling provider sees it, with a line open to its addresses and their times.
    static let withAnOpenLine = activity(
        "a day of looks with a line open", .timeline(ActivitySamples.looks),
        opened: ActivityOpened(lines: [ActivitySamples.openLine.rowID])
    )

    /// A day of 24 lines an hour, with each of its hours open.
    static let withEveryHourOpen = activity(
        "a long day with every hour open", .timeline(ActivitySamples.longDay),
        opened: ActivityOpened(
            hours: Dictionary(uniqueKeysWithValues: (0 ... 10).map { (ActivitySamples.hour($0), true) })
        )
    )

    private static let activity = [
        activity("a day of looks", .timeline(ActivitySamples.looks)), withAnOpenLine,
        activity("a long day of looks", .timeline(ActivitySamples.longDay)), withEveryHourOpen,
        activity("nothing seen", .timeline(ActivityTimeline(
            lines: [], now: ActivitySamples.now, depth: .glance, notes: ActivitySamples.looks.notes,
            covers: .yourProcesses, mayHaveMissed: true
        ))),
        activity("the sample day", .timeline(ActivitySamples.timeline)),
        activity("offline", .timeline(ActivityTimeline(
            lines: ActivitySamples.lines, now: ActivitySamples.now, depth: .glance, isOffline: true
        ))),
        activity("a day of looks, offline", .timeline(ActivityTimeline(
            lines: ActivitySamples.looks.lines, now: ActivitySamples.now, depth: .glance,
            notes: ActivitySamples.looks.notes, covers: .yourProcesses, isOffline: true
        ))),
        activity("loading", nil), activity("unavailable", ActivitySamples.unavailable),
        activity("the table", .timeline(ActivityTableSamples.timeline), depth: .detail),
        activity(
            "the table and its strip", .timeline(ActivityTableSamples.timeline), depth: .detail,
            selection: ActivityTableSamples.selected
        ),
        activity("the table offline, with what was missed", .timeline(ActivityTimeline(
            lines: [], rows: ActivityTableSamples.rows, now: ActivitySamples.now, depth: .detail,
            notes: ActivitySamples.looks.notes, covers: .yourProcesses, isOffline: true
        )), depth: .detail),
    ]

    private static func activity(
        _ name: String,
        _ page: ActivityPage?,
        depth: Depth = .glance,
        selection: ActivityLine.Identity? = nil,
        opened: ActivityOpened = ActivityOpened()
    ) -> WindowPage {
        WindowPage(section: .activity, name: name, depth: depth) {
            ActivitySectionView(page: page, selection: .constant(selection), initiallyOpened: opened)
        }
    }

    private static let agents = [
        agents("the list", .list(AgentsSamples.listWithNotice)), agents("a crowd", .crowd(AgentsSamples.crowd)),
        agents("none found, with why", .list(AgentsSamples.emptyWithNotice)),
        agents("no match", .crowd(AgentsSamples.crowdNoMatch)), agents("offline", .list(AgentsSamples.offline)),
        agents("loading", nil), agents("unavailable", .unavailable(AgentsSamples.unavailableFramed)),
        WindowPage(section: .agents, name: "a session") { AgentSessionView(page: SessionSamples.sampled) },
    ]

    private static func agents(_ name: String, _ page: AgentsPage?) -> WindowPage {
        WindowPage(section: .agents, name: name) { AgentsSectionView(page: page) }
    }

    private static let network = [
        network("a day of looks", NetworkSamples.sampledDay), network("the sample day", NetworkSamples.day),
        network("nothing seen", .empty(NetworkSamples.emptyWithGaps)),
        network("nothing yet", .empty(NetworkSamples.empty)),
        network("nothing seen, offline", .empty(NetworkEmpty(
            title: NetworkSamples.emptyWithGaps.title, notes: NetworkSamples.emptyWithGaps.notes,
            covers: .yourProcesses, isOffline: true
        ))),
        network("loading", nil), network("unavailable", .unavailable(NetworkSamples.unavailableFramed)),
    ]

    private static func network(_ name: String, _ page: NetworkPage?) -> WindowPage {
        WindowPage(section: .network, name: name) { NetworkPageView(page: page, showAll: {}) }
    }

    private static let now = [
        now("a day of looks", NowSamples.sampled), now("very much", NowSamples.veryMuch),
        now("nothing seen", NowSamples.empty), now("offline", NowSamples.offline),
        now("loading", NowSamples.loading), now("unavailable", NowSamples.unavailable),
    ]

    private static func now(_ name: String, _ page: NowPage) -> WindowPage {
        WindowPage(section: .now, name: name) {
            NowSectionView(page: page, tiles: GlanceSamples.calm.tiles, window: GlanceSamples.calm.window)
        }
    }

    private static func system(at depth: Depth) -> [WindowPage] {
        [
            WindowPage(section: .system, name: "the overview at \(depth)", depth: depth) {
                SystemOverviewView(SystemSamples.overview())
            },
            WindowPage(section: .system, name: "nothing recorded yet at \(depth)", depth: depth) {
                SystemOverviewView(SystemSamples.collecting)
            },
            WindowPage(section: .system, name: "the CPU detail at \(depth)", depth: depth) {
                CPUDetailView(CPUDetailSamples.detail())
            },
        ]
    }
}
