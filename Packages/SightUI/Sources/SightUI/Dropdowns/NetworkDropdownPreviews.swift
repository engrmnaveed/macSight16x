// SPDX-License-Identifier: Apache-2.0

import SwiftUI

// Sample data and previews are for debug builds: previews and tests. A release build has neither.
#if DEBUG

    @MainActor
    enum NetworkDropdownPreviewContent {
        /// A7c as it takes Glance's place: the back button, and the footer that opens System.
        static func network() -> some View {
            NetworkDropdownView(NetworkDropdownSamples.network, onBack: {}, onOpenSystem: {})
        }

        /// A7c's states without a value: offline, one rate with no reading and one that cannot be right, and the
        /// address not read yet.
        static func states() -> some View {
            NetworkDropdownView(NetworkDropdownSamples.states, onBack: {}, onOpenSystem: {})
        }

        /// A dropdown of the other samples, as it takes Glance's place.
        static func other(_ model: NetworkDropdown) -> some View {
            NetworkDropdownView(model, onBack: {}, onOpenSystem: {})
        }
    }

    #Preview("A7c Network · dark") {
        DropdownPreviewFrame(scheme: .dark) { NetworkDropdownPreviewContent.network() }
    }

    #Preview("A7c Network · light") {
        DropdownPreviewFrame(scheme: .light) { NetworkDropdownPreviewContent.network() }
    }

    #Preview("A7c Network, states · dark") {
        DropdownPreviewFrame(scheme: .dark) { NetworkDropdownPreviewContent.states() }
    }

    #Preview("A7c Network, no address · dark") {
        DropdownPreviewFrame(scheme: .dark) { NetworkDropdownPreviewContent.other(NetworkDropdownSamples.noAddress) }
    }

    #Preview("A7c Network, IPv6 only · dark") {
        DropdownPreviewFrame(scheme: .dark) { NetworkDropdownPreviewContent.other(NetworkDropdownSamples.ipv6Only) }
    }
#endif
