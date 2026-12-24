// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The Menu bar tab of Settings (E2): the meter as it will look, its rows, and how often it changes. The value beside
/// the meter and the separate items come in later versions.
public struct MenuBarSettingsView: View {
    @Binding private var meter: MeterArrangement
    @Binding private var pace: MeterPace

    /// Makes the tab over the two choices.
    public init(meter: Binding<MeterArrangement>, pace: Binding<MeterPace>) {
        _meter = meter
        _pace = pace
    }

    public var body: some View {
        SettingsPage {
            VStack(alignment: .leading, spacing: SettingsLayout.titleSpacing) {
                MeterPreview(arrangement: meter)
                SettingsNote(text: SettingsText.previewNote, probe: "preview.note")
            }
            SettingsSection(title: SettingsText.meterRows, note: SettingsText.meterRowsNote, probe: "rows") {
                MeterRowsList(arrangement: $meter)
            }
            SettingsSection(title: SettingsText.refresh, probe: "refresh") {
                SettingsRow(title: SettingsText.updateEvery, caption: SettingsText.updateEveryCaption, probe: "pace") {
                    PaceControl(pace: $pace)
                }
            }
        }
    }
}

/// 1 second or 5 seconds, in the design system's segmented control. The frame draws a menu, for more rates than two.
private struct PaceControl: View {
    @Binding var pace: MeterPace

    var body: some View {
        SightSegmentedControl(
            label: SettingsText.updateEvery,
            options: MeterPace.allCases,
            selection: $pace,
            name: SettingsText.pace,
            probe: "pace.control"
        ) { choice, isSelected in
            Text(verbatim: SettingsText.pace(choice))
                .sightType(.control)
                .foregroundStyle(isSelected ? SightColor.ink : SightColor.ink2)
                .frameProbe("pace.label.\(choice.rawValue)")
        }
    }
}
