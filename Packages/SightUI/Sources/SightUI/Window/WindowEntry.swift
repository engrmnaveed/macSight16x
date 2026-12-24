// SPDX-License-Identifier: Apache-2.0

/// Where in the main window a person is, as far as opening it from outside is concerned: the section shown and, for
/// System, which of its pages.
public struct WindowPlace: Sendable, Hashable {
    /// The section shown.
    public var section: MainSection

    /// System's page. Kept while another section is shown, as `MainWindowState` keeps it.
    public var systemRoute: SystemRoute

    /// Makes a place.
    public init(section: MainSection, systemRoute: SystemRoute = .overview) {
        self.section = section
        self.systemRoute = systemRoute
    }
}

/// A way into the main window from somewhere else in the app (docs/engineering/views.md §7.10).
///
/// Each is one command a person gives, and `place(from:sections:)` says where it leaves the window, so the rule is
/// tested without a window. Opening the window never makes a second one: a command given while it is open moves it.
public enum WindowEntry: Sendable, Hashable {
    /// "Open 16x Sight", in Glance's footer and in the status item's menu: the window at the section it last showed,
    /// and left where it is when it is already open.
    case app

    /// "Open System", in a metric dropdown's footer in Glance: System, at the page the dropdown's metric belongs to
    /// (the CPU dropdown opens the CPU detail, B17; the others the overview, B16), wherever the window was.
    case system(SystemRoute)

    /// "11 more services in Agents" and the line for the agents with no row, in Glance (A3, F1): the Agents section,
    /// wherever the window was. System keeps its page, as with any change of section.
    case agents

    /// Where the window is after the command, given where it was. For a closed window `place` is where it opens:
    /// the section it last showed, on System's overview. A section that is not offered is never the result.
    public func place(from place: WindowPlace, sections: [MainSection]) -> WindowPlace {
        switch self {
        case .app:
            return place
        case let .system(route):
            guard sections.contains(.system) else { return place }
            return WindowPlace(section: .system, systemRoute: route)
        case .agents:
            guard sections.contains(.agents) else { return place }
            return WindowPlace(section: .agents, systemRoute: place.systemRoute)
        }
    }
}

public extension MetricDropdown {
    /// What its "Open System" does: the CPU dropdown opens the CPU detail (B17), the others System's overview (B16),
    /// which has a panel for each of their metrics and no page of its own for any.
    var systemEntry: WindowEntry {
        switch self {
        case .cpu: .system(.cpu)
        case .memory, .network, .disk, .battery: .system(.overview)
        }
    }
}
