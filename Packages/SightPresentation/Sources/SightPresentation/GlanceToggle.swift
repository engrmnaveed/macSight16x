// SPDX-License-Identifier: Apache-2.0

import SightUI

/// Whether Glance is open and where in it a person is, and what each thing that can happen to it does
/// (docs/engineering/views.md §6.4, §6.11).
///
/// A plain click on the menu bar item opens Glance, on the strip, and a second one closes it. A tile opens its
/// metric's dropdown in the strip's place; Escape and the back button, which answers Command-[, go back from it.
/// Everything else that can happen while Glance is open closes it, from the strip and from a dropdown alike: Escape on
/// the strip, a click elsewhere (the panel loses key), the item's menu opening, a change of Space or of the displays,
/// the meter going out of sight, and opening a window of Sight's from it. The app's panel only reports these; the
/// decision is here, so a test can drive it without a window.
///
/// `dropdown` is what the person asked for last, not what is drawn: the feed builds a route's first model before it
/// swaps (`GlanceFeed.route`), and two keys pressed meanwhile do what they would have done after it.
public struct GlanceToggle: Sendable, Equatable {
    /// Something that happened to Glance or around it.
    public enum Event: Sendable, Equatable {
        /// A plain click on the menu bar item, or its press from VoiceOver or the keyboard.
        case itemClicked
        /// Escape while the panel is key.
        case escape
        /// A tile of the strip was pressed.
        case tilePressed(GlanceVitalsTile.Kind)
        /// A dropdown's back button was pressed, or Command-[, its key.
        case backPressed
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
        /// A window of Sight's takes over: "Open 16x Sight" in the strip's footer or "Open System" in a dropdown's was
        /// pressed (M1-13, M1-12), or "Update…" (M6-02), or Command-comma for Settings (M1-15).
        case openingApp
    }

    /// What the panel is to do.
    public enum Change: Sendable, Equatable {
        /// Open, on the strip.
        case open
        /// Close, whatever is shown.
        case close
        /// Swap the strip, or another dropdown, for this one (`GlanceFeed.show(_:)`).
        case show(DropdownKind)
        /// Swap the dropdown for the strip (`GlanceFeed.back()`).
        case back
    }

    /// Whether Glance is open.
    public private(set) var isOpen = false

    /// The dropdown asked for in the strip's place, or `nil` on the strip and while Glance is closed.
    public private(set) var dropdown: DropdownKind?

    /// Makes a toggle with Glance closed.
    public init() {}

    /// Takes one event, and says what the panel is to do, or `nil` when nothing changes.
    public mutating func handle(_ event: Event) -> Change? {
        switch event {
        case .itemClicked:
            guard !isOpen else { return close() }
            isOpen = true
            return .open
        case let .tilePressed(tile):
            guard isOpen, let kind = DropdownKind(tile: tile), kind != dropdown else { return nil }
            dropdown = kind
            return .show(kind)
        case .backPressed:
            return back()
        case .escape:
            return back() ?? close()
        case .lostKey(duringItemClick: true):
            return nil
        case .lostKey(duringItemClick: false), .menuOpening, .spaceChanged, .screensChanged, .meterHidden, .openingApp:
            return close()
        }
    }

    private mutating func back() -> Change? {
        guard dropdown != nil else { return nil }
        dropdown = nil
        return .back
    }

    private mutating func close() -> Change? {
        guard isOpen else { return nil }
        isOpen = false
        dropdown = nil
        return .close
    }
}
