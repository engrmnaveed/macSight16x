// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A section of the main window, in the order the frames' sidebar lists them (screen-spec B).
///
/// Every section is here, built or not, so each later ticket flips one `isBuilt`. Only built sections are offered:
/// the sidebar lists them and the window's state refuses any other, so nothing that does nothing is shown (decision
/// 43 e; a lead's ruling on M1-13).
public enum MainSection: String, CaseIterable, Sendable, Codable, Hashable, Identifiable {
    /// What is happening now (B1, B2; M2-14).
    case now
    /// The feed of what happened (B3 to B5; M2-11).
    case activity
    /// Agents and bots (B6 to B8; M2-12).
    case agents
    /// Where this Mac connects (B9 to B11; M2-13).
    case network
    /// What each app and agent has been given (B12, B13, B18; M5).
    case access
    /// Scopes and review (B14, B15; M3).
    case scopes
    /// This Mac's vitals (B16, B17; M1-13).
    case system

    public var id: Self {
        self
    }

    /// Whether the section is built in this version, and so offered.
    public var isBuilt: Bool {
        switch self {
        case .now: true
        case .activity: true
        case .agents: true
        case .network: true
        case .access: false
        case .scopes: false
        case .system: true
        }
    }

    /// The built sections, in the frames' order.
    public static var built: [MainSection] {
        allCases.filter(\.isBuilt)
    }

    /// The section the window opens on when none was kept: System while Now, Activity, Agents and Network have no live
    /// source (the lead's ruling on M2-11's review: live mode would otherwise open on "Connections aren't visible
    /// yet."), otherwise the first built one.
    public static var opening: MainSection {
        built.contains(.system) ? .system : (built.first ?? .system)
    }

    /// The section kept from an earlier run if it is built in this version, otherwise the one the window opens on.
    public static func restored(_ stored: String?) -> MainSection {
        guard let stored, let section = MainSection(rawValue: stored), section.isBuilt else { return opening }
        return section
    }

    /// Its name, as the sidebar lists it and the toolbar's title reads.
    public var title: String {
        switch self {
        case .now: WindowText.now
        case .activity: WindowText.activity
        case .agents: WindowText.agents
        case .network: WindowText.network
        case .access: WindowText.access
        case .scopes: WindowText.scopes
        case .system: WindowText.system
        }
    }

    /// The SF Symbol beside its name in the sidebar (the frames draw stand-ins; design system §7).
    public var symbol: String {
        switch self {
        case .now: "gauge.with.needle"
        case .activity: "list.bullet"
        case .agents: "sparkle"
        case .network: "point.3.connected.trianglepath.dotted"
        case .access: "key"
        case .scopes: "list.bullet.rectangle"
        case .system: "cpu"
        }
    }

    /// The depths the dial offers in the section. Activity offers 1× and 4× (B3, B4) until the piece that builds its
    /// 16× (the lead's ruling on M2-11's review: a depth that shows a blank area is something shown that does nothing);
    /// Agents offers 1× alone, since its list reads the same at every depth (ruling Q18 on M2-12), until the piece that
    /// builds a session's page at 4× (B8); Network offers 1× alone (the lead's ruling on M2-13), until the pieces that
    /// open a row in its place at 4× (B9) and show the inspector at 16× (B10); Now offers 1× alone, since its page
    /// reads the same at every depth, until something of it is built deeper; every other section offers all three, and
    /// System's 16× adds the PID on process rows (B17; a lead's ruling on M1-13).
    ///
    /// These are the depths that are built, and a day seen in full offers them all. What the window offers depends on
    /// its day too (`depths(on:)`).
    var depths: [Depth] {
        switch self {
        case .now: [.glance]
        case .activity: [.glance, .detail]
        case .agents: [.glance]
        case .network: [.glance]
        case .access: Depth.allCases
        case .scopes: Depth.allCases
        case .system: Depth.allCases
        }
    }

    /// The depths the section offers on the day the window shows: on one seen in full those that are built, and on a
    /// day of looks, as every live one is in version 1.0, 1× alone in Now, Activity, Agents, a session's page with it,
    /// and Network. Their deeper depths come to a live day with version 1.1 (docs/planning/backlog.md, M6-05). Whoever
    /// brings one to a day of looks changes its line here: that a depth is built does not offer it there. System shows
    /// this Mac's own numbers and keeps its three.
    func depths(on day: WindowDay) -> [Depth] {
        guard day == .ofLooks else { return depths }
        return switch self {
        case .now: [.glance]
        case .activity: [.glance]
        case .agents: [.glance]
        case .network: [.glance]
        case .access: depths
        case .scopes: depths
        case .system: depths
        }
    }

    /// Whether a section that offers `depths` shows the depth dial: only with more than one. A control with one choice
    /// is not a control (the lead's ruling on M2-11's review).
    static func showsDepthDial(offering depths: [Depth]) -> Bool {
        depths.count > 1
    }

    /// The help tag of a dial segment whose depth the section does not offer, drawn disabled so it never ignores a
    /// click (the lead's ruling on M2-11's review): Activity's 16× until it is built. The words are the section's own
    /// and name it. `nil` when it offers all three depths.
    func depthNotOffered(offering depths: [Depth]) -> String? {
        guard depths.count < Depth.allCases.count else { return nil }
        return switch self {
        case .now: WindowText.depthNotYet(in: title)
        case .activity: ActivityText.depthNotYet
        case .agents: WindowText.depthNotYetAgents
        case .network: WindowText.depthNotYetNetwork
        case .access: WindowText.depthNotYet(in: title)
        case .scopes: WindowText.depthNotYet(in: title)
        case .system: WindowText.depthNotYet(in: title)
        }
    }

    /// Whether the toolbar shows System's range control (B16, B17). M2's sections bring their own "Today" menu.
    public var hasSystemRange: Bool {
        self == .system
    }
}
