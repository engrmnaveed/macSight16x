// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// When a page of the System section can be seen, and what it claims (M1-13 plan §4): each thing that hides the
/// window releases the claim, and showing it again claims again.
@Suite(.hangCeiling)
struct SystemPresenceTests {
    static let open = SystemPresence(windowIsOpen: true)

    @Test func `the overview can be seen while the window is open on screen with System selected`() {
        #expect(SystemPresence().page == nil)
        #expect(Self.open.page == .overview)
        var detail = Self.open
        detail.route = .cpu
        #expect(detail.page == .cpu)
    }

    /// What can hide the window: from AppKit's side, and the displays asleep or the session switched out, which the
    /// attention board is told too.
    enum Hider: CaseIterable, Sendable {
        case closed, offScreen, minimized, appHidden, displaysAsleep, sessionSwitchedOut

        /// Hides the window, or undoes it.
        func apply(_ hidden: Bool, to presence: inout SystemPresence) {
            switch self {
            case .closed: presence.windowIsOpen = !hidden
            case .offScreen: presence.windowIsOnScreen = !hidden
            case .minimized: presence.windowIsMinimized = hidden
            case .appHidden: presence.appIsHidden = hidden
            case .displaysAsleep: presence.visibility.screensAreAwake = !hidden
            case .sessionSwitchedOut: presence.visibility.sessionIsActive = !hidden
            }
        }
    }

    /// Each of these alone hides the page; undoing it shows the page again.
    @Test(arguments: Hider.allCases)
    func `a window closed, off screen or minimized, the app hidden, or nothing seen at all, shows no page`(
        hider: Hider
    ) {
        var presence = Self.open
        hider.apply(true, to: &presence)
        #expect(presence.page == nil)
        #expect(SystemPresence.claim(for: presence.page) == .none)
        hider.apply(false, to: &presence)
        #expect(presence.page == .overview)
    }

    @Test func `another section shows no System page`() {
        for section in MainSection.allCases where section != .system {
            var presence = Self.open
            presence.section = section
            #expect(presence.page == nil)
        }
    }

    @Test func `each page claims its sources and processes, and no page claims nothing`() {
        #expect(SystemPresence.claim(for: nil) == .none)
        #expect(SystemPresence.claim(for: .overview) == AttentionBoard.Claim(
            sources: ["cpu", "memory", "network", "disk.io", "disk.space", "battery"],
            processes: true
        ))
        #expect(SystemPresence.claim(for: .cpu) == AttentionBoard.Claim(sources: ["cpu"], processes: true))
    }
}
