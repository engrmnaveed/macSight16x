// SPDX-License-Identifier: Apache-2.0

import SwiftUI

extension EnvironmentValues {
    /// Whether the connections list and the inspector scroll. They do in the app; previews and frame checks turn it
    /// off, since a region that scrolls draws nothing into an image (views.md §5.1).
    @Entry var connectionsScroll = true
}

/// The connection inspector's pane (B10; views.md §15.8): the path diagram, the summary in `body`, then Who beside
/// Where, and How much under Where, on `surface-1` with a hairline at its leading edge. It scrolls when a connection's
/// facts are taller than the window, from the top again for each connection.
///
/// It draws a prebuilt value and words nothing. Without one, for the moment between a click and the value being made,
/// it is empty, which says nothing that could be taken for data. How, Packets, Decision and the row of actions are
/// not built (M4-06), so How's place, under Who, is empty: How much stands where the frame has it.
///
/// One container for VoiceOver, "Connection inspector" (B10's `aria-label`), read in the frame's order. Nothing
/// animates.
struct ConnectionInspectorView: View {
    let connection: InspectedConnection?
    let openHelp: InspectedFact.Kind?
    let onAsk: (InspectedFact.Kind) -> Void

    @Environment(\.connectionsScroll) private var scrolls

    var body: some View {
        Group {
            if let connection {
                if scrolls {
                    ScrollView(.vertical) {
                        content(connection)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .id(connection.id)
                } else {
                    content(connection)
                }
            } else {
                Color.clear
            }
        }
        .padding(.leading, HairlineDivider.width)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(SightColor.surface1)
        .overlay(alignment: .leading) {
            HairlineDivider(.vertical)
                .frameProbe("pane.line")
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ConnectionsText.inspector)
        .frameProbe("pane")
    }

    private func content(_ connection: InspectedConnection) -> some View {
        VStack(alignment: .leading, spacing: ConnectionsLayout.paneGap) {
            ConnectionPathView(path: connection.path)
            Text(connection.summary.text)
                .sightType(ActivityStyle.sentence)
                .foregroundStyle(SightColor.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(connection.summary.spoken)
                .frameProbe("summary")
            HStack(alignment: .top, spacing: ConnectionsLayout.columnGap) {
                facts(connection.who)
                    .frameProbe("who")
                facts(connection.place)
                    .frameProbe("place")
            }
            HStack(alignment: .top, spacing: ConnectionsLayout.columnGap) {
                // How's place (M4-06).
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: 0)
                amount(connection)
                    .frameProbe("amount")
            }
        }
        .padding(ConnectionsLayout.paneInsets)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frameProbe("pane.content")
    }

    private func facts(_ section: InspectedFacts) -> some View {
        InspectedFactsView(section: section, openHelp: openHelp, onAsk: onAsk)
    }

    /// How much, with what Sight does not show as its last line (B10: `t-caption ink2`, 4 above).
    private func amount(_ connection: InspectedConnection) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            facts(connection.amount)
            Text(verbatim: connection.closing)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink2)
                .fixedSize(horizontal: false, vertical: true)
                .frameProbe("closing")
                .padding(.top, SightSpacing.space1)
        }
    }
}
