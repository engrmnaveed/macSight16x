// SPDX-License-Identifier: Apache-2.0

import SwiftUI

// Sample data and previews are for debug builds: previews and tests. A release build has neither.
#if DEBUG

    @MainActor
    enum DropdownPreviewContent {
        /// A7a as it takes Glance's place: the back button, and the footer with "Open System".
        static func cpu() -> some View {
            CPUDropdownView(DropdownSamples.cpu, open: DropdownSamples.cpuOpen, onBack: {}, onOpenSystem: {})
        }

        /// A7a with the pointer over the row of an open app.
        static func cpuPointed() -> some View {
            cpu().environment(\.rowUnderPointer, "topUsers.row.0")
        }

        /// A7a's states without a value.
        static func cpuStates() -> some View {
            CPUDropdownView(DropdownSamples.cpuStates, onBack: {}, onOpenSystem: {})
        }

        /// A7b as it takes Glance's place.
        static func memory() -> some View {
            MemoryDropdownView(DropdownSamples.memory, open: DropdownSamples.memoryOpen, onBack: {}, onOpenSystem: {})
        }

        /// A7b's states without a value.
        static func memoryStates() -> some View {
            MemoryDropdownView(DropdownSamples.memoryStates, onBack: {}, onOpenSystem: {})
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

    /// Glance whole with tiles that open their dropdowns in place, and a back button that returns (A3 §2), as its panel
    /// shows it.
    private struct GlanceWithDropdowns: View {
        @State private var shown = GlanceContent.strip(GlanceSamples.firstRun)

        var body: some View {
            GlanceView(shown, actions: GlanceActions(
                tiles: Set(GlanceVitalsTile.Kind.allCases),
                onSelectTile: { kind in
                    switch kind {
                    case .cpu: shown = .dropdown(.cpu(DropdownSamples.cpu))
                    case .memory: shown = .dropdown(.memory(DropdownSamples.memory))
                    case .network: shown = .dropdown(.network(NetworkDropdownSamples.network))
                    case .battery: shown = .dropdown(.battery(BatteryDropdownSamples.battery))
                    case .disk: shown = .dropdown(.disk(DiskDropdownSamples.disk))
                    }
                },
                onBack: { shown = .strip(GlanceSamples.firstRun) },
                onOpenWindow: { _ in }
            ))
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
        GlancePreviewFrame(scheme: .dark, width: GlanceWindow.width) { GlanceWithDropdowns() }
    }
#endif
