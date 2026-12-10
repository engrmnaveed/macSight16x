// SPDX-License-Identifier: Apache-2.0

import SwiftUI

// Sample data and previews are for debug builds: previews and tests. A release build has neither.
#if DEBUG

    /// The Glance content at its frame size, for previews and the frame checks: the content's 348 pt, or Glance's
    /// whole 360 pt for the chrome.
    struct GlancePreviewFrame<Content: View>: View {
        let scheme: ColorScheme
        var width = GlanceLayout.contentWidth
        @ViewBuilder let content: Content

        var body: some View {
            content
                .frame(width: width)
                .fixedSize(horizontal: false, vertical: true)
                .coordinateSpace(.named(FrameProbe.space))
                .modifier(FixedRendering(scheme: scheme))
        }
    }

    @MainActor
    enum GlancePreviewContent {
        /// A5, first run.
        static func firstRun() -> some View {
            GlanceVitalsView(firstRun: GlanceSamples.firstRun, onTurnOn: {}, onOpenApp: {})
        }

        /// A3's vitals regions. The actors (M2) are not drawn, so header, strip and footer meet; neither are the mode
        /// control and "Pause agents" (M3): nothing in the M1 popover may look like a control that does nothing.
        static func calm() -> some View {
            GlanceVitalsView(model: GlanceSamples.calm, onOpenApp: {}, accessory: { EmptyView() })
        }

        /// The tile states: not read yet, inside a gap, a gap mid-minute, unavailable; offline.
        static func states() -> some View {
            GlanceVitalsView(firstRun: GlanceSamples.states, onTurnOn: {}, onOpenApp: {})
        }

        /// A Mac without a battery.
        static func desktop() -> some View {
            GlanceVitalsView(firstRun: GlanceSamples.desktop, onTurnOn: {}, onOpenApp: {})
        }

        /// Glance as the app shows it in M1, in its chrome: the header, the strip, and the footer with "Open 16x
        /// Sight", which opens the main window (M1-13). The first-run block has nothing to do yet (M2), so it is left
        /// out.
        static func inApp() -> some View {
            GlanceChrome { GlanceVitalsView(firstRun: GlanceSamples.firstRun, onOpenApp: {}) }
        }

        /// A5 whole, in its chrome.
        static func firstRunInChrome() -> some View {
            GlanceChrome { firstRun() }
        }
    }

    #Preview("Glance in the app, M1 · light") {
        GlancePreviewFrame(scheme: .light, width: GlanceWindow.width) { GlancePreviewContent.inApp() }
    }

    #Preview("Glance in the app, M1 · dark") {
        GlancePreviewFrame(scheme: .dark, width: GlanceWindow.width) { GlancePreviewContent.inApp() }
    }

    #Preview("A5 Glance in its chrome · dark") {
        GlancePreviewFrame(scheme: .dark, width: GlanceWindow.width) { GlancePreviewContent.firstRunInChrome() }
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
#endif
