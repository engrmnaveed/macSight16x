// SPDX-License-Identifier: Apache-2.0

import SwiftUI

// Sample data and previews are for debug builds: previews and tests. A release build has neither.
#if DEBUG

    @MainActor
    enum DiskDropdownPreviewContent {
        /// A7d as it takes Glance's place: the back button, and no footer until Glance opens the System section.
        static func disk() -> some View {
            DiskDropdownView(DiskDropdownSamples.disk, open: DiskDropdownSamples.diskOpen, onBack: {})
        }

        /// A7d's states without a value.
        static func diskStates() -> some View {
            DiskDropdownView(DiskDropdownSamples.diskStates, onBack: {})
        }
    }

    #Preview("A7d Disk · dark") {
        DropdownPreviewFrame(scheme: .dark) { DiskDropdownPreviewContent.disk() }
    }

    #Preview("A7d Disk · light") {
        DropdownPreviewFrame(scheme: .light) { DiskDropdownPreviewContent.disk() }
    }

    #Preview("A7d Disk, states · dark") {
        DropdownPreviewFrame(scheme: .dark) { DiskDropdownPreviewContent.diskStates() }
    }

    #Preview("A7d Disk, states · light") {
        DropdownPreviewFrame(scheme: .light) { DiskDropdownPreviewContent.diskStates() }
    }
#endif
