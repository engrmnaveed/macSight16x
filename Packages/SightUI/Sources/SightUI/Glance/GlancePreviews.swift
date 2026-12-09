// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The Glance content at its frame size, for previews and the frame checks.
struct GlancePreviewFrame<Content: View>: View {
    let scheme: ColorScheme
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(width: GlanceLayout.contentWidth)
            .fixedSize(horizontal: false, vertical: true)
            .coordinateSpace(.named(FrameProbe.space))
            .environment(\.colorScheme, scheme)
            .environment(\.sightFormatter, GlanceSamples.formatter)
    }
}

/// The mode pill as A3 draws it, standing in for the real control (M3).
struct GlanceModePillStandIn: View {
    var body: some View {
        Button {} label: {
            HStack(spacing: SightSpacing.space1) {
                Text(verbatim: "Guard")
                Image(systemName: "chevron.down")
                    .imageScale(.small)
            }
        }
        .buttonStyle(.sightPlain)
    }
}

@MainActor
enum GlancePreviewContent {
    /// A5, first run.
    static func firstRun() -> some View {
        GlanceVitalsView(firstRun: GlanceSamples.firstRun, onTurnOn: {}, onOpenApp: {})
    }

    /// A3's vitals regions: the actors' place is left empty (M2).
    static func calm() -> some View {
        GlanceVitalsView(
            model: GlanceSamples.calm,
            onPauseAgents: {},
            onOpenApp: {},
            accessory: { GlanceModePillStandIn() },
            middle: { Color.clear.frame(height: SightSize.sizeRow2) }
        )
    }

    /// The tile states: not read yet, inside a gap, a gap mid-minute, unavailable; offline.
    static func states() -> some View {
        GlanceVitalsView(firstRun: GlanceSamples.states, onTurnOn: {}, onOpenApp: {})
    }

    /// A Mac without a battery.
    static func desktop() -> some View {
        GlanceVitalsView(firstRun: GlanceSamples.desktop, onTurnOn: {}, onOpenApp: {})
    }
}

#Preview("A5 Glance, first run · light") {
    GlancePreviewFrame(scheme: .light) { GlancePreviewContent.firstRun() }
}

#Preview("A5 Glance, first run · dark") {
    GlancePreviewFrame(scheme: .dark) { GlancePreviewContent.firstRun() }
}

#Preview("A3 Glance, calm, vitals regions · light") {
    GlancePreviewFrame(scheme: .light) { GlancePreviewContent.calm() }
}

#Preview("A3 Glance, calm, vitals regions · dark") {
    GlancePreviewFrame(scheme: .dark) { GlancePreviewContent.calm() }
}

#Preview("Glance, tile states · light") {
    GlancePreviewFrame(scheme: .light) { GlancePreviewContent.states() }
}

#Preview("Glance, tile states · dark") {
    GlancePreviewFrame(scheme: .dark) { GlancePreviewContent.states() }
}

#Preview("Glance, Mac without a battery · dark") {
    GlancePreviewFrame(scheme: .dark) { GlancePreviewContent.desktop() }
}
