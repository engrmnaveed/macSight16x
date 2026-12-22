// SPDX-License-Identifier: Apache-2.0

import SwiftUI

// Previews are for debug builds: previews and tests. A release build has none.
#if DEBUG

    /// The connections list and the inspector as B10 draws them, for previews, the frame checks and the reference
    /// images.
    @MainActor
    enum ConnectionPreviewContent {
        /// The first window's content area, 972 × 708, and the smallest's, 752 × 548.
        static let first = WindowLayout.detailSize(window: WindowLayout.firstSize)
        static let minimum = WindowLayout.detailSize(window: WindowLayout.minimumSize)

        /// The list and the pane in a content area, drawn whole.
        static func content(
            _ connection: InspectedConnection? = ConnectionSamples.hold,
            list: ConnectionList? = nil,
            openHelp: InspectedFact.Kind? = nil,
            size: CGSize = first
        ) -> some View {
            let shown = list ?? connection.map(ConnectionSamples.list(with:)) ?? ConnectionSamples.list
            return WindowContentArea {
                ConnectionsView(
                    shown,
                    inspected: connection,
                    selection: .constant(connection?.id),
                    openHelp: .constant(openHelp)
                )
            }
            .environment(\.connectionsScroll, false)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped()
            .frameProbe("content")
        }

        /// A preview whose list and pane can be used: rows and "?" answer clicks, the keys move the selection.
        struct Live: View {
            @State private var selection: ConnectionListItem.Identity? = ConnectionSamples.hold.id
            @State private var openHelp: InspectedFact.Kind?

            var body: some View {
                WindowContentArea {
                    ConnectionsView(
                        ConnectionSamples.list(with: ConnectionSamples.hold),
                        inspected: ConnectionSamples.states.map(\.connection).first { $0.id == selection },
                        selection: $selection,
                        openHelp: $openHelp
                    )
                }
                .frame(width: first.width, height: first.height)
            }
        }
    }

    #Preview("B10, to try") {
        ConnectionPreviewContent.Live()
    }

    #Preview("B10, dark") {
        WindowPreviewFrame(scheme: .dark) { ConnectionPreviewContent.content(openHelp: .pid) }
    }

    #Preview("B10, light") {
        WindowPreviewFrame(scheme: .light) { ConnectionPreviewContent.content() }
    }

    #Preview("B10, smallest window") {
        WindowPreviewFrame(scheme: .light) {
            ConnectionPreviewContent.content(size: ConnectionPreviewContent.minimum)
        }
    }

    #Preview("The list alone") {
        WindowPreviewFrame(scheme: .light) {
            ConnectionPreviewContent.content(nil, list: ConnectionSamples.everyKind)
        }
    }

    #Preview("Held") {
        WindowPreviewFrame(scheme: .light) { ConnectionPreviewContent.content(ConnectionSamples.waiting) }
    }

    #Preview("Every field known") {
        WindowPreviewFrame(scheme: .light) { ConnectionPreviewContent.content(ConnectionSamples.known) }
    }

    #Preview("No field known") {
        WindowPreviewFrame(scheme: .light) { ConnectionPreviewContent.content(ConnectionSamples.notKnown) }
    }

    #Preview("Name hidden") {
        WindowPreviewFrame(scheme: .light) { ConnectionPreviewContent.content(ConnectionSamples.nameHidden) }
    }

    #Preview("Another account") {
        WindowPreviewFrame(scheme: .light) { ConnectionPreviewContent.content(ConnectionSamples.anotherAccount) }
    }

    #Preview("This Mac") {
        WindowPreviewFrame(scheme: .light) { ConnectionPreviewContent.content(ConnectionSamples.thisMac) }
    }

    #Preview("Long, smallest window") {
        WindowPreviewFrame(scheme: .light) {
            ConnectionPreviewContent.content(
                ConnectionSamples.long,
                size: CGSize(width: ConnectionPreviewContent.minimum.width, height: 1100)
            )
        }
    }

#endif
