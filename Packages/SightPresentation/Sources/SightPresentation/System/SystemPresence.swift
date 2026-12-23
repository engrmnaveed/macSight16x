// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightUI
import SightVitals

/// Whether a page of the System section can be seen, from what AppKit says of the main window, and what that page
/// claims on the attention board (M1-13 plan §4).
///
/// A page can be seen while the window is open and on screen (its occlusion state says it is visible: not on another
/// Space, not covered), not minimized, the app not hidden, the System section selected, and the displays awake and the
/// person's session active, as the attention board is told (`AttentionBoard.setVisibility`). The app reports each
/// change; this says what follows, so the rule is tested without a window.
public struct SystemPresence: Sendable, Equatable {
    /// Whether the main window exists and has been shown.
    public var windowIsOpen: Bool

    /// Whether any part of the window is visible on screen, as its occlusion state says.
    public var windowIsOnScreen: Bool

    /// Whether the window is minimized to the Dock.
    public var windowIsMinimized: Bool

    /// Whether the app is hidden.
    public var appIsHidden: Bool

    /// The section the window shows.
    public var section: MainSection

    /// The page of the System section the window shows.
    public var route: SystemRoute

    /// Whether the displays are awake and the person's session active: while not, nothing Sight shows can be seen.
    public var visibility: MeterVisibility

    /// Makes a presence. By default the window is closed.
    public init(
        windowIsOpen: Bool = false,
        windowIsOnScreen: Bool = true,
        windowIsMinimized: Bool = false,
        appIsHidden: Bool = false,
        section: MainSection = .system,
        route: SystemRoute = .overview,
        visibility: MeterVisibility = MeterVisibility()
    ) {
        self.windowIsOpen = windowIsOpen
        self.windowIsOnScreen = windowIsOnScreen
        self.windowIsMinimized = windowIsMinimized
        self.appIsHidden = appIsHidden
        self.section = section
        self.route = route
        self.visibility = visibility
    }

    /// The System page that can be seen now, or `nil` when none can.
    public var page: SystemRoute? {
        canBeSeen(.system) ? route : nil
    }

    /// Whether a section can be seen now: the window open, on screen and not minimized, the app not hidden, the
    /// section selected, and the displays awake and the session active. System's page follows it, and so does
    /// Activity's minute tick (views.md §13.8).
    public func canBeSeen(_ section: MainSection) -> Bool {
        windowIsOpen && windowIsOnScreen && !windowIsMinimized && !appIsHidden && self.section == section
            && visibility.canBeSeen
    }

    /// The sources System's overview shows at every depth (B16): CPU, memory, network, disk activity, disk space, the
    /// battery, the temperatures, the fans and the GPU.
    public static let overviewSources: Set<MetricSourceID> = [
        CPUFacts.source, MemoryFacts.source, NetworkMetrics.source, DiskIOMetrics.source, DiskSpaceMetrics.source,
        BatteryMetric.source, TemperatureMetric.source, FanMetric.source, GPUMetric.source,
    ]

    /// The source the overview shows from 4× only: the power of the parts of the chip, which is read only while
    /// something that shows it is open (`docs/decisions.md` #42).
    public static let partPowerSource = ComponentPowerMetric.source

    /// The sources the CPU detail shows (B17).
    public static let cpuDetailSources: Set<MetricSourceID> = [CPUFacts.source]

    /// What a page claims while it can be seen at a depth: the sources it shows there and the process list, which both
    /// pages show; nothing when no page can be seen.
    public static func claim(for page: SystemRoute?, at depth: Depth) -> AttentionBoard.Claim {
        page.map { AttentionBoard.Claim(sources: $0.sources(at: depth), processes: true) } ?? .none
    }
}
