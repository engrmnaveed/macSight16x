// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// What the window shows in a built section until its screen arrives: the section's content area, empty, inside the
/// content's insets. System shows it until pull requests D (B16) and E (B17).
///
/// It draws nothing and VoiceOver finds nothing in it: an empty surface says nothing that could be taken for data.
public struct SectionPlaceholder: View {
    /// Makes the placeholder.
    public init() {}

    public var body: some View {
        Color.clear
            .frameProbe("content")
            .padding(WindowLayout.contentInsets)
            .accessibilityHidden(true)
    }
}
