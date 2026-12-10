// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// What VoiceOver reads for each part of the dropdowns that is put together from more than one piece (copy guide
/// §5), pinned word for word.
@MainActor
struct DropdownSpokenTests {
    // MARK: Memory

    /// The pressure before the system's first report is not a failure and not loading: "not reported yet".
    @Test(arguments: [
        (MemoryPressureState.notReadYet, "not reported yet"),
        (.normal, "Normal"),
        (.elevated, "Elevated"),
        (.high, "High"),
        (.noReading, "no reading right now"),
        (.unavailable(nil), "not available"),
        (.unavailable(.notSupportedBySystem), "not available on this version of macOS"),
    ])
    func `the pressure reads its level or the state in its place`(state: MemoryPressureState, value: String) {
        #expect(MemoryDropdownView.pressureReadout(state).spoken == value)
    }

    @Test func `the pressure before its first report shows a fixed text, not a skeleton`() {
        #expect(MemoryDropdownView.pressureReadout(.notReadYet).shown == .word("Not reported yet"))
    }
}
