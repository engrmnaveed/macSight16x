// SPDX-License-Identifier: Apache-2.0

import SwiftUI

extension EnvironmentValues {
    /// Whether a view can be given VoiceOver's focus (`readingFocus(_:)`). True in a window. Previews and frame checks
    /// set `false`: on macOS 27.0 an image leaves out everything under SwiftUI's `accessibilityFocused`, and an image
    /// has no focus to give (`docs/engineering/views.md` §5.1).
    @Entry var givesReadingFocus = true
}

/// A view that can be given VoiceOver's focus, or the same view without it where there is no focus to give.
struct ReadingFocus<Content: View, Focused: View>: View {
    let content: Content
    let focused: Focused

    @Environment(\.givesReadingFocus) private var isGiven

    var body: some View {
        if isGiven {
            focused.frameProbe("readingFocus")
        } else {
            content
        }
    }
}

/// SwiftUI's `accessibilityFocused`, both forms, for a view that is also drawn into images. No other source uses
/// SwiftUI's own (`ReadingFocusTests`).
extension View {
    /// Moves VoiceOver's focus here when the binding becomes true, and tells the binding when the focus comes or goes.
    func readingFocus(_ isFocused: AccessibilityFocusState<Bool>.Binding) -> some View {
        ReadingFocus(content: self, focused: accessibilityFocused(isFocused))
    }

    /// Moves VoiceOver's focus here when the binding takes the value, and tells the binding when it comes or goes.
    func readingFocus<Value: Hashable>(
        _ focused: AccessibilityFocusState<Value>.Binding,
        equals value: Value
    ) -> some View {
        ReadingFocus(content: self, focused: accessibilityFocused(focused, equals: value))
    }
}
