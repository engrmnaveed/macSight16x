// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// Spike S6's test host: a window of plain buttons that activates and deactivates the listen-only client, asks the
/// system for its state, reads and saves the client's report, asks for each permission whose prompt the spike measures,
/// tries to open the permission databases, and adds itself as a startup item. Throwaway spike code, not the product's
/// app. It captures nothing through a permission it is given, starts no program and does not use the network.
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
