// SPDX-License-Identifier: Apache-2.0

/// Whether Glance is open, and what each thing that can happen to it does (docs/engineering/views.md §6.4).
///
/// A plain click on the menu bar item opens Glance and a second one closes it. Everything else that can happen while
/// it is open closes it: Escape, a click elsewhere (the panel loses key), the item's menu opening, a change of Space
/// or of the displays, the meter going out of sight, and opening the main window from Glance's footer. The app's
/// panel only reports these; the decision is here, so a test can drive it without a window.
public struct GlanceToggle: Sendable, Equatable {
    /// Something that happened to Glance or around it.
    public enum Event: Sendable, Equatable {
        /// A plain click on the menu bar item, or its press from VoiceOver or the keyboard.
        case itemClicked
        /// Escape while the panel is key.
        case escape
        /// The panel stopped being the key window. `duringItemClick` when the click that took key was on the item
        /// itself: that click's own action closes Glance, so this one must not, or the click would open it again.
        case lostKey(duringItemClick: Bool)
        /// The item's menu is about to open.
        case menuOpening
        /// The active Space changed.
        case spaceChanged
        /// A display was added, removed or rearranged.
        case screensChanged
        /// The meter can no longer be seen: the displays sleep or the person's session is switched out.
        case meterHidden
        /// "Open 16x Sight" in Glance's footer was pressed: the main window takes over (M1-13).
        case openingApp
    }

    /// What the panel is to do.
    public enum Change: Sendable, Equatable {
        case open
        case close
    }

    /// Whether Glance is open.
    public private(set) var isOpen = false

    /// Makes a toggle with Glance closed.
    public init() {}

    /// Takes one event, and says whether Glance opens or closes, or `nil` when nothing changes.
    public mutating func handle(_ event: Event) -> Change? {
        switch event {
        case .itemClicked:
            isOpen.toggle()
            return isOpen ? .open : .close
        case .lostKey(duringItemClick: true):
            return nil
        case .escape, .lostKey(duringItemClick: false), .menuOpening, .spaceChanged, .screensChanged, .meterHidden,
             .openingApp:
            guard isOpen else { return nil }
            isOpen = false
            return .close
        }
    }
}
