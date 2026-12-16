// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The host's window: plain buttons, and the events newest first, as fixed names and numbers. Nothing here looks like
/// a prompt of the system's.
struct HostView: View {
    let model: HostModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Spike S6: a listen-only Endpoint Security client, for the test Mac only.")
            HStack {
                Button("Activate") { model.activate() }
                Button("Deactivate") { model.deactivate() }
                Button("Status") { model.status() }
                Button("Save report") { model.saveReport() }
            }
            List(model.events.reversed()) { event in
                Text(([event.kind.rawValue] + event.numbers.map(String.init)).joined(separator: " "))
                    .font(.body.monospaced())
            }
        }
        .padding()
        .frame(minWidth: 520, minHeight: 360)
    }
}
