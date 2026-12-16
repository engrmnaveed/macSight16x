// SPDX-License-Identifier: Apache-2.0

import SwiftUI

// Sample data and previews are for debug builds: previews and tests. A release build has neither.
#if DEBUG

    @MainActor
    enum BatteryPreviewContent {
        /// A7e as it takes Glance's place: the back button, and no footer until Glance opens the System section.
        static func battery() -> some View {
            BatteryDropdownView(BatteryDropdownSamples.battery, open: BatteryDropdownSamples.open, onBack: {})
        }

        /// A7e's states without a value.
        static func states() -> some View {
            BatteryDropdownView(BatteryDropdownSamples.states, onBack: {})
        }

        /// A7e with its footer, as it stands once Glance can open the System section.
        static func withFooter() -> some View {
            BatteryDropdownView(BatteryDropdownSamples.battery, onBack: {}, onOpenSystem: {})
        }
    }

    #Preview("A7e Battery · dark") {
        DropdownPreviewFrame(scheme: .dark) { BatteryPreviewContent.battery() }
    }

    #Preview("A7e Battery · light") {
        DropdownPreviewFrame(scheme: .light) { BatteryPreviewContent.battery() }
    }

    #Preview("A7e Battery, states · dark") {
        DropdownPreviewFrame(scheme: .dark) { BatteryPreviewContent.states() }
    }

    #Preview("A7e Battery, states · light") {
        DropdownPreviewFrame(scheme: .light) { BatteryPreviewContent.states() }
    }

    #Preview("A7e Battery, with the footer · dark") {
        DropdownPreviewFrame(scheme: .dark) { BatteryPreviewContent.withFooter() }
    }
#endif
