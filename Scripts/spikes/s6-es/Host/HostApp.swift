// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// Spike S6's test host: a window of plain buttons that activates and deactivates the listen-only client, asks the
/// system for its state, and saves the client's report. Throwaway spike code, not the product's app. Part 3c completes
/// it (the report read back, the permission prompts, the startup item); nothing here starts a program or uses the
/// network.
@main
struct HostApp: App {
    @State private var model = HostModel()

    var body: some Scene {
        Window("S6 test host", id: "s6-test-host") {
            HostView(model: model)
        }
        .windowResizability(.contentMinSize)
    }
}
