// SPDX-License-Identifier: Apache-2.0

import Testing

// Reads: App

/// What the main window is told of its day, read from the app's sources (docs/engineering/views.md §7.9).
///
/// A live day offers fewer depths than the sample day (M6-05), and what decides it is one word on the way from the
/// app's start to the window's state. No test of the app makes the window's controller, since it takes the person's own
/// defaults by itself (§5.5), so these hold the two lines that hand the word on.
@Suite(.hangCeiling)
struct MainWindowSourceTests {
    private typealias App = SettingsWindowSourceTests

    @Test func `the app makes the window's state in one place, and says there which day it shows`() throws {
        #expect(try App.lines { $0.contains("MainWindowState(") } == [
            "MainWindowController.swift: "
                + "let state = MainWindowState(section: MainSection.restored(kept), isDemo: isDemo)",
        ])
    }

    @Test func `the window's controller is told the day the app runs on`() throws {
        #expect(try App.holds([
            "let mainWindow = MainWindowController(",
            "isDemo: wiring.isDemo, handle: windowHandle, windows: shared.windows,",
        ], in: "AppDelegate.swift"))
    }
}
