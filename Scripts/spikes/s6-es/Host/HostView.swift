// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The host's window: plain buttons, the host's events newest first, and the client's newest report as lines, all as
/// fixed names and numbers. Nothing here looks like a prompt of the system's.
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
            HStack {
                Button("Try permission databases") { model.tryPermissionDatabases() }
                Button("Add startup item") { model.addStartupItem() }
                Button("Remove startup item") { model.removeStartupItem() }
            }
            Text("Each button below asks macOS for one permission. The host uses none of them.")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), alignment: .leading)], alignment: .leading) {
                ForEach(PermissionPrompt.all) { prompt in
                    Button(prompt.label) { model.ask(prompt) }
                }
            }
            HSplitView {
                List(model.events.reversed()) { event in
                    line(HostModel.time(event.timeMs) + " " + event.text)
                }
                .frame(minWidth: 320)
                .accessibilityLabel("Events, newest first")
                List(Array(model.reportLines.enumerated()), id: \.offset) { entry in
                    line(entry.element)
                }
                .frame(minWidth: 320)
                .accessibilityLabel("The client's report")
            }
        }
        .padding()
        .frame(minWidth: 900, minHeight: 560)
    }

    private func line(_ text: String) -> some View {
        Text(text)
            .font(.body.monospaced())
            .textSelection(.enabled)
    }
}
