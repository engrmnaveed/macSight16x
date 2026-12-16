// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The fixed words of the main window's shell, in US English, the base localization: the sections' names (the
/// frames' sidebar), the depth dial's (artboard 00), the range control's and the back button's. Proposed for the
/// copy guide with M1-13 (the plan's §9); the lead adds them there. Sentences that say what is happening, such as the
/// demo mode notice under the title, are inputs.
enum WindowText {
    // MARK: Sections

    static let sections = String(
        localized: "Sections",
        bundle: .module,
        comment: "VoiceOver name of the main window's sidebar, the list of its sections."
    )
    static let now = String(localized: "Now", bundle: .module, comment: "Main window section: what is happening now.")
    static let activity = String(
        localized: "Activity",
        bundle: .module,
        comment: "Main window section: the feed of what happened."
    )
    static let agents = String(localized: "Agents", bundle: .module, comment: "Main window section: agents and bots.")
    static let network = String(
        localized: "Network",
        bundle: .module,
        comment: "Main window section: where this Mac connects."
    )
    static let access = String(
        localized: "Access",
        bundle: .module,
        comment: "Main window section: what each app and agent has been given."
    )
    static let scopes = String(
        localized: "Scopes",
        bundle: .module,
        comment: "Main window section: the scopes and what waits for review."
    )
    static let system = String(
        localized: "System",
        bundle: .module,
        comment: "Main window section: this Mac's vitals (B16)."
    )
    static let cpuTitle = String(
        localized: "CPU",
        bundle: .module,
        comment: "Title of the System section's CPU detail (B17)."
    )

    /// The back button's name: "Back to System". The argument is the title of the page it returns to.
    static func back(to title: String) -> String {
        String(
            localized: "Back to \(title)",
            bundle: .module,
            comment: "VoiceOver name of the toolbar's back button. The argument is the page it returns to."
        )
    }

    /// What the back button on an Agents session's page returns to, after "Back to": the frame's "Back to all agents"
    /// (B7), not the pattern's "Back to Agents". Proposed.
    static let allAgents = String(
        localized: "all agents",
        bundle: .module,
        comment: "The words after 'Back to' in the name of the back button on one agent's page, which goes to the list."
    )

    // MARK: Depth dial (artboard 00)

    static let depth = String(
        localized: "Depth",
        bundle: .module,
        comment: "VoiceOver name of the depth dial, the control that shows more or less detail."
    )
    static let glance = String(localized: "Glance", bundle: .module, comment: "The depth dial at 1×: sentences.")
    static let detail = String(localized: "Detail", bundle: .module, comment: "The depth dial at 4×: rows.")
    static let inspect = String(localized: "Inspect", bundle: .module, comment: "The depth dial at 16×: everything.")
    static let glanceHelp = String(
        localized: "Glance. Sentences.",
        bundle: .module,
        comment: "Help tag of the depth dial's 1× segment (artboard 00)."
    )
    static let detailHelp = String(
        localized: "Detail. Rows.",
        bundle: .module,
        comment: "Help tag of the depth dial's 4× segment (artboard 00)."
    )
    static let inspectHelp = String(
        localized: "Inspect. The instrument.",
        bundle: .module,
        comment: "Help tag of the depth dial's 16× segment (artboard 00)."
    )
    /// The help tag of a dial segment whose depth Agents does not offer, read by VoiceOver as its hint. Proposed.
    static let depthNotYetAgents = String(
        localized: "Not available in Agents yet",
        bundle: .module,
        comment: "Help tag of a depth dial segment that is disabled in Agents, which does not offer that depth yet."
    )
    /// The help tag of a dial segment whose depth Network does not offer, read by VoiceOver as its hint. Proposed.
    static let depthNotYetNetwork = String(
        localized: "Not available in Network yet",
        bundle: .module,
        comment: "Help tag of a depth dial segment that is disabled in Network, which does not offer that depth yet."
    )

    /// The help tag of a dial segment whose depth a section with no words of its own does not offer: "Not available
    /// in System yet". The argument is the section's title. Activity, Agents and Network have words of their own.
    static func depthNotYet(in title: String) -> String {
        String(
            localized: "Not available in \(title) yet",
            bundle: .module,
            comment: "Help tag of a disabled depth dial segment. The argument is the name of the section."
        )
    }

    static let glanceShown = String(localized: "1×", bundle: .module, comment: "The depth dial's 1× segment.")
    static let detailShown = String(localized: "4×", bundle: .module, comment: "The depth dial's 4× segment.")
    static let inspectShown = String(localized: "16×", bundle: .module, comment: "The depth dial's 16× segment.")

    // MARK: Depth menu items (EXP-3)

    /// Proposed, awaiting the owner's word (views.md §7.9): the View menu's item for one step deeper.
    static let showMoreDetail = String(
        localized: "Show More Detail",
        bundle: .module,
        comment: "View menu item that makes the current section's depth one step deeper (Command-plus)."
    )
    /// Proposed, awaiting the owner's word (views.md §7.9): the View menu's item for one step shallower.
    static let showLessDetail = String(
        localized: "Show Less Detail",
        bundle: .module,
        comment: "View menu item that makes the current section's depth one step shallower (Command-minus)."
    )

    // MARK: Range (B16, B17)

    static let range = String(
        localized: "Range for every chart",
        bundle: .module,
        comment: "VoiceOver name of the toolbar control that sets the time range of every chart in System (B16)."
    )
    static let hourShown = String(localized: "1 h", bundle: .module, comment: "Range control: the last hour.")
    static let dayShown = String(localized: "24 h", bundle: .module, comment: "Range control: the last 24 hours.")
    static let weekShown = String(localized: "7 d", bundle: .module, comment: "Range control: the last 7 days.")
    static let monthShown = String(localized: "30 d", bundle: .module, comment: "Range control: the last 30 days.")
    static let hourSpoken = String(
        localized: "1 hour",
        bundle: .module,
        comment: "VoiceOver: the range control's last hour."
    )
    static let daySpoken = String(
        localized: "24 hours",
        bundle: .module,
        comment: "VoiceOver: the range control's last 24 hours."
    )
    static let weekSpoken = String(
        localized: "7 days",
        bundle: .module,
        comment: "VoiceOver: the range control's last 7 days."
    )
    static let monthSpoken = String(
        localized: "30 days",
        bundle: .module,
        comment: "VoiceOver: the range control's last 30 days."
    )
}
