// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightPresentation
import Testing

/// What a press of the menu bar item does, and when its menu opens (docs/engineering/architecture.md §7). The run loop
/// is the main thread's own, run here for a moment in the mode that is named. No item and no menu is made.
///
/// One at a time: a test that runs the loop would do what another has asked of it, from inside its own task.
@MainActor
@Suite(.serialized, .hangCeiling)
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

    /// The mode AppKit waits in for the app's answer to a quit: `NSModalPanelRunLoopMode`.
    private static let waiting = RunLoop.Mode("NSModalPanelRunLoopMode")

    /// Waits as AppKit does for that answer, which the app gives from a task: in a loop of its own, until the task has
    /// run or the time is up. Says whether it ran.
    private static func isAnswered(within limit: TimeInterval) -> Bool {
        CFRunLoopAddCommonMode(CFRunLoopGetMain(), CFRunLoopMode(waiting.rawValue as CFString))
        // Something for the mode to wait for, or the loop returns at once.
        let port = Port()
        RunLoop.main.add(port, forMode: waiting)
        defer { RunLoop.main.remove(port, forMode: waiting) }
        let counts = Counts()
        Task { counts.turns += 1 }
        let end = Date(timeIntervalSinceNow: limit)
        while counts.turns == 0, end > .now {
            RunLoop.main.run(mode: waiting, before: end)
        }
        return counts.turns == 1
    }

    /// The limit is reached only when the quit is asked for from a task again.
    @Test func `a quit asked for after the press is answered, and one from a task is not`() async {
        // A test runs in a task, as the action for VoiceOver once asked for the quit.
        #expect(!Self.isAnswered(within: 0.1))
        let isAnswered = await withCheckedContinuation { continuation in
            StatusItemPresses.afterPress { continuation.resume(returning: Self.isAnswered(within: 10)) }
        }
        #expect(isAnswered)
    }
}
