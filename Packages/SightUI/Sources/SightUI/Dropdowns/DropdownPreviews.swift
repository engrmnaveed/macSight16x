// SPDX-License-Identifier: Apache-2.0

import SwiftUI

// Sample data and previews are for debug builds: previews and tests. A release build has neither.
#if DEBUG

    @MainActor
    enum DropdownPreviewContent {
        /// A7a as it takes Glance's place: the back button, and no footer until the System section exists (M1-13).
        static func cpu() -> some View {
            CPUDropdownView(DropdownSamples.cpu, open: DropdownSamples.cpuOpen, onBack: {})
        }

        /// A7a's states without a value.
        static func cpuStates() -> some View {
            CPUDropdownView(DropdownSamples.cpuStates, onBack: {})
        }

        /// A7b as it takes Glance's place.
        static func memory() -> some View {
            MemoryDropdownView(DropdownSamples.memory, open: DropdownSamples.memoryOpen, onBack: {})
        }

        /// A7b's states without a value.
        static func memoryStates() -> some View {
            MemoryDropdownView(DropdownSamples.memoryStates, onBack: {})
        }
    }

    /// A dropdown drawn whole, every part at once: previews and the frame checks do not scroll.
    struct DropdownPreviewFrame<Content: View>: View {
        let scheme: ColorScheme
        @ViewBuilder let content: Content

        var body: some View {
            GlancePreviewFrame(scheme: scheme) { content }
                .environment(\.dropdownHeightLimit, .infinity)
        }
    }

    /// Glance with tiles that open their dropdowns in place, and a back button that returns (A3 §2).
    private struct GlanceWithDropdowns: View {
        @State private var shown: MetricDropdown?

        var body: some View {
            if let shown {
                MetricDropdownView(shown, onBack: { self.shown = nil })
            } else {
                GlanceVitalsView(
                    model: GlanceSamples.calm,
                    onSelectTile: { kind in
                        switch kind {
                        case .cpu: shown = .cpu(DropdownSamples.cpu)
                        case .memory: shown = .memory(DropdownSamples.memory)
                        case .network, .battery, .disk: shown = nil
                        }
                    },
                    onOpenApp: {},
                    accessory: { EmptyView() }
                )
            }
        }
    }

    #Preview("A7a CPU · dark") {
        DropdownPreviewFrame(scheme: .dark) { DropdownPreviewContent.cpu() }
    }

    #Preview("A7a CPU · light") {
        DropdownPreviewFrame(scheme: .light) { DropdownPreviewContent.cpu() }
    }

    #Preview("A7a CPU, states · dark") {
        DropdownPreviewFrame(scheme: .dark) { DropdownPreviewContent.cpuStates() }
    }

    #Preview("A7b Memory · dark") {
        DropdownPreviewFrame(scheme: .dark) { DropdownPreviewContent.memory() }
    }

    #Preview("A7b Memory, states · dark") {
        DropdownPreviewFrame(scheme: .dark) { DropdownPreviewContent.memoryStates() }
    }

    #Preview("Glance, a tile opens its dropdown in place · dark") {
        GlancePreviewFrame(scheme: .dark) { GlanceWithDropdowns() }
    }
#endif
