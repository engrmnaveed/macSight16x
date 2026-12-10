// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import SwiftUI
import Testing

/// The parts every dropdown shares that a render cannot show: the key the back button answers.
///
/// Sending the key to a dropdown in a window would test that the button carries it, but that needs AppKit, which
/// `SightUI` and its tests may not import (architecture §3). So this pins the key the button is given; that the view
/// attaches it is checked with the accessibility pass (M1-17).
@MainActor
struct DropdownScaffoldTests {
    /// Command-[ goes back, as Back does across macOS (views.md §3).
    @Test func `the back button's key is Command-[`() {
        #expect(DropdownKeys.back.key == KeyEquivalent("["))
        #expect(DropdownKeys.back.modifiers == .command)
    }
}
