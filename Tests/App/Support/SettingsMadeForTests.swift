// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightDemo
import Testing

/// The Settings window as the app makes it, over choices that are kept nowhere. It is never shown.
@MainActor
enum SettingsMadeForTests {
    /// The controller, with the tabs of demo mode or those of live mode. In both, what the tabs show is demo mode's: a
    /// test reaches no login item and no setting of whoever runs it. One that asks where the window has room makes up a
    /// display.
    static func controller(
        withDemoTabs isDemo: Bool, room: SettingsRoom = SettingsRoom()
    ) -> SettingsWindowController {
        let session = DemoSession(scenario: DemoScenario(now: DemoScenario.sampleNow(in: .gmt)))
        let day = DemoDay(session: session, observer: .sampler, files: GlanceOnTheSampleDay.files)
        return SettingsWindowController(WindowsShare(isDemo: true), nil, isDemo ? day : nil, room: room) {
            DemoScenario.sampleNow(in: .gmt)
        }
    }

    /// The tabs of a window that the controller made.
    static func tabs(of window: NSWindow) throws -> NSTabViewController {
        try #require(window.contentViewController as? NSTabViewController)
    }
}
