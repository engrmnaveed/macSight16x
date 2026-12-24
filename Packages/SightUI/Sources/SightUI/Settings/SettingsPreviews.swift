// SPDX-License-Identifier: Apache-2.0

import SwiftUI

// Previews are for debug builds: previews and tests. A release build has none.
#if DEBUG

    /// The tabs of Settings as the frames draw them, for previews, the frame checks and the reference images.
    @MainActor
    enum SettingsPreviewContent {
        /// The row for opening at login with a line under it, in the state it goes with.
        static func loginItem(_ line: LoginItemRow.Line) -> LoginItemRow {
            switch line {
            case .caption, .offInSystemSettings, .notAdded: LoginItemRow(isOn: false, canChange: true, line: line)
            case .notRemoved: LoginItemRow(isOn: true, canChange: true, line: line)
            case .moveToApplications, .demoMode: LoginItemRow(isOn: false, canChange: false, line: line)
            }
        }

        /// The General tab (E1).
        static func general(
            _ line: LoginItemRow.Line = .caption,
            appearance: AppearanceChoice = .system,
            notices: Notices? = notices
        ) -> GeneralSettingsView {
            GeneralSettingsView(
                loginItem: loginItem(line),
                appearance: .constant(appearance),
                notices: notices,
                actions: GeneralSettingsActions(setLoginItem: { _ in }, openLoginItems: {})
            )
        }

        /// Every line the row for opening at login can have, one card under another.
        static func loginItems() -> some View {
            VStack(spacing: SightSpacing.space2) {
                ForEach(LoginItemRow.Line.allCases, id: \.self) { line in
                    VStack(spacing: 0) {
                        LoginItemSettingRow(row: loginItem(line), set: { _ in }, openLoginItems: {})
                    }
                    .systemCard()
                }
            }
            .padding(SettingsLayout.contentInsets)
            .frame(width: SettingsLayout.width)
            .background(SightColor.surface0)
        }

        /// Texts in place of the files.
        static let notices = Notices { "The text of \($0.rawValue)." }
    }

    #Preview("E1 General, light") {
        WindowPreviewFrame(scheme: .light) { SettingsPreviewContent.general() }
    }

    #Preview("E1 General, dark") {
        WindowPreviewFrame(scheme: .dark) { SettingsPreviewContent.general() }
    }

#endif
