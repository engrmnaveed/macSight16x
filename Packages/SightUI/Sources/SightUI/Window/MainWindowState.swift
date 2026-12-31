// SPDX-License-Identifier: Apache-2.0

import Observation
import SightCore

/// What the main window holds while the app runs: the section shown, one depth per section, System's range, System's
/// route, Agents' route and the row selected in Activity's table (docs/engineering/views.md §7, §13.11, §14.0).
///
/// The app keeps one for the whole run, through closing and opening the window, so depth and range last for the run
/// and each launch starts at 1× and an hour (PRD §2: every view opens in plain language). The section is kept between
/// runs by the app. Only the sections it is given can be selected, the built ones unless a test says otherwise.
/// `deepen()` and `shallow()` act on the current section within the depths it offers; the View menu's Command-+ and
/// Command-− call them (`DepthCommand`), and `canDeepen` and `canShallow` say when they do something.
@MainActor
@Observable
public final class MainWindowState {
    /// The sections that can be selected, in the frames' order.
    public let sections: [MainSection]

    /// The section shown.
    public private(set) var section: MainSection

    /// Which page of System is shown.
    public private(set) var systemRoute: SystemRoute = .overview

    /// Which page of Agents is shown: its list or one session's page (views.md §14.0). It is never kept: it goes back
    /// to the list when Agents is left, chosen again or opened again, so a session's page never outlives the visit,
    /// and nothing of it is stored.
    public private(set) var agentsRoute: AgentsRoute = .list {
        didSet {
            guard oldValue != agentsRoute else { return }
            let leave = leavingSession
            leavingSession = nil
            leave?()
        }
    }

    @ObservationIgnored private var leavingSession: (@MainActor () -> Void)?

    /// The time every chart in System shows, shared by the overview and the CPU detail.
    public var systemRange: SystemRange = .hour

    /// The row selected in Activity's table at 4× (B4), whose detail strip shows, or `nil` (views.md §13.11). It is
    /// the window's, so that Escape clears it whatever holds the keyboard's focus (`goBackOnEscape()`); it is cleared
    /// when Activity is left or leaves 4×, and by the table when its row is no longer shown.
    public var activitySelection: ActivityLine.Identity?

    /// Whether the selected row's explanation ("What is New?") is open. It is the window's too, so that Escape closes
    /// it before it clears the selection (the lead's ruling F7); it closes whenever the selection changes.
    public var isActivityExplaining = false

    /// Each section's depth, once it has been changed from 1×.
    private var depths: [MainSection: Depth] = [:]

    /// How the day that the window shows was seen: a day of looks offers fewer depths (`MainSection.depths(on:)`).
    private let day: WindowDay

    /// Makes a state on `section` if it is built, otherwise on the section the window opens on
    /// (`MainSection.opening`); at 1× and an hour. Whoever makes it says which day the window shows: there is no
    /// default, so that a live window cannot offer what only a day seen in full has.
    public convenience init(section: MainSection? = nil, day: WindowDay) {
        self.init(section: section, sections: MainSection.built, day: day)
    }

    /// Makes a state that may select `sections`, on `section` if it is one of them, otherwise on the section the
    /// window opens on if it is one of them (System while Now, Activity, Agents and Network have no live source: the
    /// lead's ruling on M2-11's review), otherwise on the first of them.
    init(section: MainSection?, sections: [MainSection], day: WindowDay) {
        self.sections = sections
        self.day = day
        let opening = sections.contains(MainSection.opening) ? MainSection.opening : nil
        self.section = section.flatMap { sections.contains($0) ? $0 : nil } ?? opening ?? sections.first ?? .system
    }

    // MARK: Sections

    /// Shows a section. A section that cannot be selected changes nothing; another section opens on its first page,
    /// and Activity's selection is cleared as Activity is left, as its order and its chip go back to their first.
    /// Choosing Agents while it is shown opens its list, from a session's page; System's row chosen again is left as
    /// it is.
    public func select(_ section: MainSection) {
        guard sections.contains(section) else { return }
        if section == self.section {
            if section == .agents {
                agentsRoute = .list
            }
            return
        }
        self.section = section
        clearActivitySelection()
        agentsRoute = .list
        if section == .system {
            systemRoute = .overview
        }
    }

    /// Readies the state for the window opening again: System opens on its overview, never inside the CPU detail,
    /// Agents on its list, and Activity with no row selected.
    public func prepareForOpening() {
        systemRoute = .overview
        agentsRoute = .list
        clearActivitySelection()
    }

    /// No row selected in Activity's table, and no explanation open.
    private func clearActivitySelection() {
        activitySelection = nil
        isActivityExplaining = false
    }

    // MARK: Entry points

    /// Where the window is: the section shown and System's page.
    public var place: WindowPlace {
        WindowPlace(section: section, systemRoute: systemRoute)
    }

    /// Takes a command from outside the window (Glance's "Open 16x Sight" and "Open System", the status item's menu)
    /// and moves the window to where it leads (`WindowEntry.place(from:sections:)`). A command that leads to Agents
    /// opens its list, from a session's page too. Giving the same command again changes nothing.
    public func open(_ entry: WindowEntry) {
        let target = entry.place(from: place, sections: sections)
        guard sections.contains(target.section) else { return }
        if target.section != section {
            clearActivitySelection()
            agentsRoute = .list
        }
        if entry == .agents {
            agentsRoute = .list
        }
        section = target.section
        systemRoute = target.systemRoute
    }

    // MARK: Depth

    /// The current section's depth.
    public var depth: Depth {
        depth(of: section)
    }

    /// A section's depth: 1× until it is changed.
    public func depth(of section: MainSection) -> Depth {
        depths[section] ?? .glance
    }

    /// The depths the current section offers on the day the window shows. Everything that shows or changes the depth
    /// goes by these: the dial, the View menu's two items and `setDepth(_:)`.
    var offeredDepths: [Depth] {
        section.depths(on: day)
    }

    /// Whether the toolbar shows the depth dial: only where the current section offers more than one depth.
    var showsDepthDial: Bool {
        MainSection.showsDepthDial(offering: offeredDepths)
    }

    /// The help tag of a dial segment whose depth the current section does not offer (`MainSection`).
    var depthNotOffered: String? {
        section.depthNotOffered(offering: offeredDepths)
    }

    /// Sets the current section's depth, brought within the depths it offers. Activity's selection is cleared when
    /// Activity leaves 4×, the one depth with a table to select in.
    public func setDepth(_ depth: Depth) {
        let depth = depth.clamped(to: offeredDepths)
        depths[section] = depth
        if section == .activity, depth != .detail {
            clearActivitySelection()
        }
    }

    /// Whether the current section has a depth deeper than the one it is at, so the menu's item can be enabled.
    public var canDeepen: Bool {
        depth.deeper(within: offeredDepths) != depth
    }

    /// Whether the current section has a depth shallower than the one it is at, so the menu's item can be enabled.
    public var canShallow: Bool {
        depth.shallower(within: offeredDepths) != depth
    }

    /// One step deeper in the current section, within the depths it offers; nothing past 16×.
    public func deepen() {
        setDepth(depth.deeper(within: offeredDepths))
    }

    /// One step shallower in the current section, within the depths it offers; nothing past 1×.
    public func shallow() {
        setDepth(depth.shallower(within: offeredDepths))
    }

    // MARK: System's route

    /// Shows the CPU detail (B17), from the CPU panel; Glance's "Open System" goes there through `open(_:)`.
    public func showCPUDetail() {
        guard sections.contains(.system) else { return }
        if section != .system {
            clearActivitySelection()
            agentsRoute = .list
        }
        section = .system
        systemRoute = .cpu
    }

    // MARK: Agents' route

    /// Shows one session's page (B7), from a row of the list or from outside the window. Nothing happens while Agents
    /// is not offered.
    public func showAgentSession(_ session: SessionID, onLeave: (@MainActor () -> Void)? = nil) {
        guard sections.contains(.agents) else { return }
        if section != .agents {
            clearActivitySelection()
        }
        section = .agents
        agentsRoute = .session(session)
        leavingSession = onLeave
    }

    /// Returns from a detail page to its section's first page; on a first page, nothing.
    public func goBack() {
        switch section {
        case .system: systemRoute = .overview
        case .agents: agentsRoute = .list
        default: break
        }
    }

    /// Answers Escape for the window: goes back from a detail page, or in Activity closes the selected row's
    /// explanation when it is open, and otherwise clears the table's selection and so closes its detail strip (the
    /// lead's rulings D14 and F7), and says it did; otherwise it changes nothing and says so, so the key is left to
    /// whatever else would take it.
    public func goBackOnEscape() -> Bool {
        if section == .activity {
            let state = ActivitySelection.State(selection: activitySelection, isExplaining: isActivityExplaining)
            let escape = ActivitySelection.escaping(state)
            activitySelection = escape.state.selection
            isActivityExplaining = escape.state.isExplaining
            return escape.handled
        }
        let onDetailPage = switch section {
        case .system: systemRoute != .overview
        case .agents: agentsRoute.isSession
        default: false
        }
        guard onDetailPage else { return false }
        goBack()
        return true
    }

    // MARK: Title

    /// The title the toolbar shows: the section's name, or the detail page's ("CPU"). An Agents session's page keeps
    /// the section's name, as the frame's heading.
    public var title: String {
        if section == .system, systemRoute == .cpu {
            return WindowText.cpuTitle
        }
        return section.title
    }

    /// What the back button returns to, in the words that follow "Back to" ("System", "all agents") when the page has
    /// a back button, otherwise `nil`.
    public var backPage: String? {
        switch section {
        case .system where systemRoute == .cpu: MainSection.system.title
        case .agents where agentsRoute.isSession: WindowText.allAgents
        default: nil
        }
    }

    /// The back button's name when the page has one ("Back to System", "Back to all agents"), otherwise `nil`.
    public var backTitle: String? {
        backPage.map(WindowText.back(to:))
    }
}
