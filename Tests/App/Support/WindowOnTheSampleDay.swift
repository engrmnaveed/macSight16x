// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightCore
import SightDemo
import SightExplain
@testable import SightPresentation
@testable import SightUI
import SwiftUI
import Testing

/// The main window as the app makes it in demo mode, over the sample day as one observer saw it: the sampling provider,
/// unless a test says otherwise, since its day is the one kind that version 1.0 has. It is never shown, and it is given
/// no place, so nothing is read from the person's defaults or kept there.
///
/// Places are given from the window's top left.
@MainActor
final class WindowOnTheSampleDay {
    let state: MainWindowState
    let window: MainWindow
    private let feeds: MainWindowFeeds
    private let report = Report()
    /// Holds what the feeds read, and what makes them.
    private let glance: GlanceOnTheSampleDay

    /// Takes where the named parts of the page stand, as they are laid out.
    private final class Report {
        var parts: [String: CGRect] = [:]
    }

    init(size: CGSize, seenBy observer: DemoObserver = .sampler) {
        let glance = GlanceOnTheSampleDay(seenBy: observer)
        self.glance = glance
        let state = MainWindowState(section: .system, day: WindowDay(sample: glance.day))
        self.state = state
        let vitals = glance.day.session.vitals
        let activity = DemoActivityFeeds(day: glance.day, vitals: vitals).makeFeed()
        feeds = MainWindowFeeds(
            system: glance.wiring.makeSystemFeed(board: glance.board, range: state.systemRange),
            now: NowFeeds(wiring: glance.wiring, board: glance.board, agents: glance.agents).makeFeed(beside: activity),
            activity: activity,
            agents: glance.agents.makeFeed(),
            network: DemoNetworkFeeds(day: glance.day, vitals: vitals).makeFeed()
        )
        let subtitle = StatusItemText.demoModeNotice
        let content = MainWindowContent(state: state, subtitle: subtitle, feeds: feeds)
            .coordinateSpace(.named(FrameProbe.space))
            .environment(\.frameProbesEnabled, true)
            .onPreferenceChange(FrameProbe.Key.self) { [report] parts in
                // Reported while the window is laid out, which is on the main actor.
                MainActor.assumeIsolated { report.parts = parts }
            }
        window = MainWindow.make(showing: content, state: state, subtitle: subtitle)
        window.setContentSize(size)
    }

    /// Chooses a section and a depth, and returns once the section's page has been read and laid out. The feeds are
    /// told what the sections' controllers tell them. A depth that the window does not offer on its day fails the test:
    /// the page would stand at another one.
    func show(_ section: MainSection, at depth: Depth = .glance) async {
        state.select(section)
        state.setDepth(depth)
        #expect(state.depth(of: section) == depth, "\(section) is not offered at \(depth)")
        feeds.activity.setDepth(state.depth(of: .activity))
        feeds.activity.setShown(section == .activity)
        feeds.agents.setShown(section == .agents)
        feeds.network.setShown(section == .network)
        feeds.now.setShown(section == .now)
        feeds.system.setPage(section == .system ? state.systemRoute : nil)
        if section == .now {
            await settleNow()
        }
        await feeds.activity.settle()
        await feeds.agents.settle()
        await feeds.network.reading?.value
        await feeds.system.settle()
        settle()
    }

    /// Shows System's CPU detail, as a press on the overview's CPU panel does, and returns once it is laid out.
    func showCPUDetail() async {
        state.showCPUDetail()
        feeds.system.setPage(state.systemRoute)
        await feeds.system.settle()
        settle()
    }

    /// Returns once Now has read its vitals and then its day.
    private func settleNow() async {
        while feeds.now.vitalsBuilt == 0 {
            await Task.yield()
        }
        await feeds.now.reads.reading?.value
        guard case .listed = feeds.now.page.content else {
            Issue.record("Now lists no day")
            return
        }
    }

    /// Stops the feeds, as the window's closing does.
    func close() {
        feeds.system.close()
        feeds.now.close()
        feeds.activity.close()
        feeds.agents.close()
        feeds.network.close()
    }

    /// Lays the window out, and again for what was set while it was laid out.
    private func settle() {
        for _ in 0 ..< 5 {
            window.layoutIfNeeded()
            RunLoop.main.run(until: .now)
        }
    }

    // MARK: - Where things stand

    /// The parts of the page that the views name.
    var parts: [String: CGRect] {
        report.parts
    }

    /// The day that Activity shows.
    var day: ActivityTimeline {
        get throws {
            guard case let .timeline(day) = feeds.activity.page else {
                Issue.record("Activity shows no day")
                throw NoDay()
            }
            return day
        }
    }

    private struct NoDay: Error {}

    /// How small a person can make the window.
    var leastSize: CGSize {
        window.contentMinSize
    }

    /// Gives the window a size, and returns the one it has once it is laid out.
    func size(whenGiven size: CGSize) -> CGSize? {
        window.setContentSize(size)
        settle()
        return window.contentView?.frame.size
    }

    /// The room under the title strip, beside the sidebar too.
    var underTheTitle: CGRect {
        fromTheTop(window.contentLayoutRect)
    }

    /// The split view between the sidebar and the page.
    private var split: NSSplitView {
        get throws {
            let splits = views.compactMap { $0 as? NSSplitView }
            return try #require(splits.count == 1 ? splits.first : nil)
        }
    }

    /// How wide the sidebar is: nothing where it is hidden, though its view keeps its width there.
    var sidebarWidth: CGFloat {
        get throws {
            let split = try split
            let sidebar = try #require(split.arrangedSubviews.first)
            return split.isSubviewCollapsed(sidebar) ? 0 : sidebar.frame.width
        }
    }

    /// Drags the line between the sidebar and the page elsewhere, with the mouse.
    func dragSidebar(to width: CGFloat) throws {
        try split.dragLine(to: width)
        settle()
    }

    /// The rows of the sidebar.
    var sidebarRows: [CGRect] {
        get throws {
            let tables = views.compactMap { $0 as? NSTableView }
            let table = try #require(tables.count == 1 ? tables.first : nil)
            return (0 ..< table.numberOfRows).map { fromTheTop(table.convert(table.rect(ofRow: $0), to: nil)) }
        }
    }

    /// The page's own scroll view. The sidebar has one too, over its table.
    private var page: NSScrollView {
        get throws {
            let pages = views.compactMap { $0 as? NSScrollView }.filter { !($0.documentView is NSTableView) }
            return try #require(pages.count == 1 ? pages.first : nil)
        }
    }

    /// Whether the page has more than there is room for under the title.
    var pageIsLongerThanItsRoom: Bool {
        get throws {
            let page = try page
            let room = page.contentView.bounds.height - page.contentInsets.top
            return try #require(page.documentView).frame.height > room
        }
    }

    /// Scrolls the page to its first or its last line, as a person does. Its height is known only once its lines are
    /// made, which they are as they come into sight, so it goes on for a while.
    func scroll(toEnd: Bool) throws {
        let page = try page
        // A page that scrolls from its very top reaches up under the title, and begins that much further down.
        let first = -page.contentInsets.top
        for _ in 0 ..< 10 {
            let last = try #require(page.documentView).frame.height - page.contentView.bounds.height
            page.contentView.scroll(to: CGPoint(x: page.contentView.bounds.minX, y: toEnd ? max(last, first) : first))
            page.reflectScrolledClipView(page.contentView)
            settle()
        }
    }

    private var views: [NSView] {
        var found = [window.contentView].compactMap(\.self)
        var next = 0
        while next < found.count {
            found += found[next].subviews
            next += 1
        }
        return found
    }

    private func fromTheTop(_ rect: CGRect) -> CGRect {
        let height = window.contentView?.frame.height ?? 0
        return CGRect(x: rect.minX, y: height - rect.maxY, width: rect.width, height: rect.height)
    }
}
