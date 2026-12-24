// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// What the General tab asks of the app.
public struct GeneralSettingsActions {
    var setLoginItem: @MainActor (Bool) -> Void
    var openLoginItems: @MainActor () -> Void
    var setAutomaticUpdates: @MainActor (Bool) -> Void
    var pressUpdates: @MainActor () -> Void

    /// Makes the actions: the switch for opening at login, the button that opens System Settings, the switch for
    /// automatic checks, and the button of the row that says what is known of updates.
    public init(
        setLoginItem: @escaping @MainActor (Bool) -> Void,
        openLoginItems: @escaping @MainActor () -> Void,
        setAutomaticUpdates: @escaping @MainActor (Bool) -> Void,
        pressUpdates: @escaping @MainActor () -> Void
    ) {
        self.setLoginItem = setLoginItem
        self.openLoginItems = openLoginItems
        self.setAutomaticUpdates = setAutomaticUpdates
        self.pressUpdates = pressUpdates
    }
}

/// The General tab of Settings (E1): opening at login, the windows' appearance, updates, and what Sight is, with its
/// source and its licenses.
public struct GeneralSettingsView: View {
    private let loginItem: LoginItemRow
    @Binding private var appearance: AppearanceChoice
    private let updates: UpdateSettings?
    private let notices: Notices?
    private let actions: GeneralSettingsActions

    @State private var showsNotices = false

    /// Makes the tab. With no notices, as in a build that lacks them, their row is not there; with nothing about
    /// updates, as in a copy whose own version can't be read, that card is not.
    public init(
        loginItem: LoginItemRow,
        appearance: Binding<AppearanceChoice>,
        updates: UpdateSettings?,
        notices: Notices?,
        actions: GeneralSettingsActions
    ) {
        self.loginItem = loginItem
        _appearance = appearance
        self.updates = updates
        self.notices = notices
        self.actions = actions
    }

    public var body: some View {
        SettingsPage {
            SettingsSection(title: SettingsText.startup, probe: "startup") {
                LoginItemSettingRow(
                    row: loginItem,
                    set: actions.setLoginItem,
                    openLoginItems: actions.openLoginItems
                )
            }
            SettingsSection(title: SettingsText.appearance, probe: "appearance") {
                SettingsRow(title: SettingsText.appearance, probe: "appearance.row") {
                    AppearanceControl(appearance: $appearance)
                }
            }
            if let updates {
                SettingsSection(title: SettingsText.updates, probe: "updates") {
                    UpdateSettingsRows(
                        updates: updates,
                        setAutomatic: actions.setAutomaticUpdates,
                        press: actions.pressUpdates
                    )
                }
            }
            SettingsSection(title: SettingsText.about, probe: "about") {
                AboutRow()
                if notices != nil {
                    licenses.topHairline()
                }
            }
        }
        .sheet(isPresented: $showsNotices) {
            if let notices {
                NoticesView(notices) { showsNotices = false }
            }
        }
    }

    /// The row that opens the notices (M6-18).
    private var licenses: some View {
        SettingsRow(title: SettingsText.licenses, caption: SettingsText.licensesCaption, probe: "licenses") {
            Button(SettingsText.viewLicenses) { showsNotices = true }
                .buttonStyle(.sightPlain)
                .frameProbe("licenses.view")
        }
    }
}

/// Match system, Light or Dark, in the design system's segmented control (E1: `.seg` named "Appearance").
private struct AppearanceControl: View {
    @Binding var appearance: AppearanceChoice

    var body: some View {
        SightSegmentedControl(
            label: SettingsText.appearance,
            options: AppearanceChoice.allCases,
            selection: $appearance,
            name: SettingsText.appearance,
            probe: "appearance.control"
        ) { choice, isSelected in
            Text(verbatim: SettingsText.appearance(choice))
                .sightType(.control)
                .foregroundStyle(isSelected ? SightColor.ink : SightColor.ink2)
                .frameProbe("appearance.label.\(choice.rawValue)")
        }
    }
}

/// What Sight is, and where its source is (E1's About). The link opens the person's browser; Sight asks the network
/// for nothing.
private struct AboutRow: View {
    /// The levels of the mark as the frame draws it.
    private static let mark = MeterPicture(cpu: 3, memory: 2, network: 4, agents: 1)

    var body: some View {
        SettingsRow(title: SettingsText.freeAndOpen, caption: SettingsText.noAccount, probe: "source") {
            MeterView(Self.mark, multiple: SettingsLayout.markMultiple)
                .frameProbe("source.mark")
        } controls: {
            if let source = URL(string: SightProduct.repository) {
                Link(destination: source) {
                    Text(verbatim: SettingsText.viewSource)
                        .sightType(.body)
                        .foregroundStyle(SightColor.ink)
                        .underline()
                }
                .buttonStyle(.plain)
                .frameProbe("source.link")
            }
        }
    }
}
