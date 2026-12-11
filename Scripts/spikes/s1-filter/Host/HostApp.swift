// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// Spike S1's host: a window of fixed buttons that activates the watch-only filter, turns it on and off, removes it,
/// and saves what it saw as numbers. Throwaway spike code, not the product's app.
@main
struct HostApp: App {
    @State private var model = HostModel()

    var body: some Scene {
        Window("S1 test host", id: "s1-host") {
            HostView(model: model)
        }
        .windowResizability(.contentMinSize)
    }
}
