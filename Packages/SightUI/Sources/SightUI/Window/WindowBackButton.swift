// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The toolbar's back button on a detail page (B17: a quiet button with a left chevron), read "Back to System" and
/// answering Command-[.
public struct WindowBackButton: View {
    private let page: String
    private let action: @MainActor () -> Void

    /// Makes the button that returns to a page, named by its title.
    public init(to page: String, action: @escaping @MainActor () -> Void) {
        self.page = page
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.left")
                .font(TypeStyle.control.font)
        }
        .buttonStyle(.sightQuietGlyph)
        .keyboardShortcut(WindowKeys.back)
        .spoken(WindowSpoken.back(to: page))
        .helpTag(WindowText.back(to: page))
        .frameProbe("back")
    }
}
