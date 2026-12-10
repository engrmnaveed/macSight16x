// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightDemo

/// Puts the menu bar item in place once the app has finished launching, and starts demo mode when the
/// launch argument asks for it.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItemController: StatusItemController?

    /// The sample day and its providers when the app was started in demo mode, otherwise `nil`. Screens read
    /// connections, processes and vitals from here; outside demo mode there is no provider yet (M1-10, M2).
    private(set) var demo: DemoSession?

    func applicationDidFinishLaunching(_: Notification) {
        if DemoMode.isRequested(in: ProcessInfo.processInfo.arguments) {
            let session = DemoSession(scenario: DemoScenario(now: DemoScenario.sampleNow(in: .current)))
            // Nothing listens yet. Consumers that need the day so far subscribe before this call.
            session.start()
            demo = session
        }
        statusItemController = StatusItemController(showsDemoData: demo != nil)
    }
}
