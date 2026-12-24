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
            updates: UpdateSettings? = UpdateSamples.settings,
            notices: Notices? = notices
        ) -> GeneralSettingsView {
            GeneralSettingsView(
                loginItem: loginItem(line),
                appearance: .constant(appearance),
                updates: updates,
                notices: notices,
                actions: GeneralSettingsActions(
                    setLoginItem: { _ in }, openLoginItems: {}, setAutomaticUpdates: { _ in }, pressUpdates: {}
                )
            )
        }

        /// The card for updates in each of its shapes, one under another.
        static func updateCards() -> some View {
            VStack(spacing: SightSpacing.space2) {
                ForEach([
                    UpdateSamples.settings, UpdateSamples.settingsWithNewer, UpdateSamples.settingsNotSigned,
                    UpdateSamples.settingsInDemoMode, UpdateSamples.settingsFromSource,
                ], id: \.self) { updates in
                    VStack(spacing: 0) {
                        UpdateSettingsRows(updates: updates, setAutomatic: { _ in }, press: {})
                    }
                    .systemCard()
                }
            }
            .padding(SettingsLayout.contentInsets)
            .frame(width: SettingsLayout.width)
            .background(SightColor.surface0)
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

        /// The rows release 1.0 can light: every one but the agents', which has no source there yet.
        nonisolated static let meterRows: Set<MeterRow> = [.cpu, .memory, .network]

        /// The Menu bar tab (E2).
        static func menuBar(
            _ meter: MeterArrangement = MeterArrangement(offering: meterRows),
            pace: MeterPace = .everySecond
        ) -> MenuBarSettingsView {
            MenuBarSettingsView(meter: .constant(meter), pace: .constant(pace))
        }

        /// The same tab with another order, a row off and the slower rate.
        static func menuBarArranged() -> MenuBarSettingsView {
            menuBar(
                MeterArrangement(order: [.network, .cpu, .memory], hidden: [.cpu], offering: meterRows),
                pace: .everyFiveSeconds
            )
        }
    }

    #Preview("E1 General, light") {
        WindowPreviewFrame(scheme: .light) { SettingsPreviewContent.general() }
    }

    #Preview("E1 General, dark") {
        WindowPreviewFrame(scheme: .dark) { SettingsPreviewContent.general() }
    }

    #Preview("E2 Menu bar, light") {
        WindowPreviewFrame(scheme: .light) { SettingsPreviewContent.menuBar() }
    }

    #Preview("E2 Menu bar, dark") {
        WindowPreviewFrame(scheme: .dark) { SettingsPreviewContent.menuBar() }
    }

#endif
