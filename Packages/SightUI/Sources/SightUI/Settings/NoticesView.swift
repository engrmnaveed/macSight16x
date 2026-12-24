// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The sheet that shows Sight's notices and its license, whole, as the files have them (M6-18). The text can be
/// selected. Done and Escape close it.
struct NoticesView: View {
    private let notices: Notices
    private let done: @MainActor () -> Void

    /// Makes the sheet, with what closes it.
    init(_ notices: Notices, done: @escaping @MainActor () -> Void) {
        self.notices = notices
        self.done = done
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: SettingsText.licenses)
                .sightType(.heading)
                .foregroundStyle(SightColor.ink)
                .accessibilityAddTraits(.isHeader)
                .padding(SettingsLayout.noticesInset)
            HairlineDivider()
            ScrollView {
                NoticesText(notices: notices)
            }
            HairlineDivider()
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                Button(SettingsText.done, action: done)
                    .buttonStyle(.sightPlain)
                    .keyboardShortcut(.cancelAction)
                    .frameProbe("notices.done")
            }
            .padding(SettingsLayout.noticesInset)
        }
        .frame(width: SettingsLayout.noticesSize.width, height: SettingsLayout.noticesSize.height)
        .background(SightColor.surface1)
    }
}

/// The two texts, one under the other, in the type for data: the license is set in columns.
struct NoticesText: View {
    let notices: Notices

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.noticesInset) {
            text(notices.notice)
            HairlineDivider()
            text(notices.license)
        }
        .padding(SettingsLayout.noticesInset)
    }

    private func text(_ whole: String) -> some View {
        Text(verbatim: whole)
            .sightType(.dataSmall)
            .foregroundStyle(SightColor.ink)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
