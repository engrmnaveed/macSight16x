// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightPresentation
import Testing

/// What a press of the menu bar item does, and when its menu opens (docs/engineering/architecture.md §7). The run loop
/// is the main thread's own, run here for a moment in the mode that is named. No item and no menu is made.
@MainActor
struct StatusItemPressesTests {
    /// Counts what is asked of the app, and the run loop's turns.
    @MainActor
    private final class Counts {
        var glance = 0
        var menu = 0
        var turns = 0
        /// Done while the menu is open.
        var whileOpen: () -> Void = {}

        func presses() -> StatusItemPresses {
            StatusItemPresses(onPrimaryClick: { self.glance += 1 }, openMenu: {
                self.menu += 1
                self.whileOpen()
            })
        }
    }

    /// The mode that AppKit's loops for a press, a menu and a drag run in: `NSEventTrackingRunLoopMode`.
    private static let tracking = RunLoop.Mode("NSEventTrackingRunLoopMode")

    private static let secondary = StatusItemPress.mouse(isSecondary: true, withControl: false)

    /// Asks the main thread's loop for a turn in a mode, and counts it.
    private static func countTurn(in mode: RunLoop.Mode, _ counts: Counts) {
        RunLoop.main.perform(inModes: [mode]) {
            MainActor.assumeIsolated { counts.turns += 1 }
        }
    }

    /// Runs the main thread's loop in a mode, and says whether it went on there.
    private static func run(_ mode: RunLoop.Mode) -> Bool {
        let counts = Counts()
        countTurn(in: mode, counts)
        RunLoop.main.run(mode: mode, before: .now)
        return counts.turns == 1
    }

    @Test(arguments: [
        (StatusItemPress.mouse(isSecondary: false, withControl: false), false),
        (.mouse(isSecondary: true, withControl: false), true),
        (.mouse(isSecondary: false, withControl: true), true),
        (.mouse(isSecondary: true, withControl: true), true),
        (.other, false),
    ])
    func `a secondary click and a Control-click open the menu, and any other press opens Glance`(
        press: StatusItemPress, opensMenu: Bool
    ) {
        let counts = Counts()
        let presses = counts.presses()
        presses.take(press)
        #expect(counts.glance == (opensMenu ? 0 : 1), "Glance is told inside the press")
        #expect(counts.menu == 0, "the menu is not opened inside the press")
        #expect(Self.run(.default))
        #expect(Self.run(.default))
        #expect(counts.glance == (opensMenu ? 0 : 1))
        #expect(counts.menu == (opensMenu ? 1 : 0))
    }

    /// The item's action has returned, and AppKit's loop for the press still runs, until the mouse is let go. In an app
    /// that mode is a common one, so what is asked of the common modes runs inside the press.
    @Test func `the menu does not open while the press is still followed`() {
        CFRunLoopAddCommonMode(CFRunLoopGetMain(), CFRunLoopMode(Self.tracking.rawValue as CFString))
        let counts = Counts()
        let presses = counts.presses()
        presses.take(Self.secondary)
        Self.countTurn(in: .common, counts)
        #expect(Self.run(Self.tracking))
        #expect(counts.turns == 1, "what is asked of the common modes runs inside the press")
        #expect(counts.menu == 0)
        #expect(Self.run(.default))
        #expect(counts.menu == 1)
    }

    @Test func `the action for VoiceOver opens the same menu, once, after it has returned`() {
        let counts = Counts()
        let presses = counts.presses()
        presses.askForMenu()
        #expect(counts.menu == 0)
        #expect(Self.run(.default))
        #expect(Self.run(.default))
        #expect(counts.menu == 1)
        #expect(counts.glance == 0)
    }

    @Test func `presses that come before the menu has closed open it once, and one after that opens it again`() {
        let counts = Counts()
        let presses = counts.presses()
        counts.whileOpen = { presses.askForMenu() }
        presses.take(Self.secondary)
        presses.take(Self.secondary)
        presses.askForMenu()
        #expect(Self.run(.default))
        #expect(Self.run(.default))
        #expect(counts.menu == 1)
        presses.take(Self.secondary)
        #expect(Self.run(.default))
        #expect(counts.menu == 2)
    }
}
