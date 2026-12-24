// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// A titled card of rows in a tab of Settings (E1: `section`, `.lbl` and `.card`). The title is a heading for
/// VoiceOver.
struct SettingsSection<Rows: View>: View {
    let title: String
    /// What the frame checks call the section.
    let probe: String
    @ViewBuilder let rows: Rows

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.titleSpacing) {
            // `.lbl` in the frame is 11/14 semibold, which no type token is; `caption` is the nearest (as System's).
            Text(verbatim: title)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink3)
                .accessibilityAddTraits(.isHeader)
                .frameProbe(probe + ".title")
                .padding(.horizontal, SettingsLayout.titleInset)
            VStack(spacing: 0) { rows }
                .systemCard()
                .frameProbe(probe + ".card")
        }
    }
}

/// One row of a card in Settings (E1: `.setrow`): a mark if it has one, its name, a line under it, and its controls
/// at the end.
///
/// The name and the line are read as one element, before the controls. A row with no line leaves its name to its
/// control, which carries it, so it is not read twice.
struct SettingsRow<Mark: View, Controls: View>: View {
    let title: String
    var caption: String?
    /// What the frame checks call the row.
    let probe: String
    @ViewBuilder let mark: Mark
    @ViewBuilder let controls: Controls

    var body: some View {
        HStack(spacing: SettingsLayout.rowSpacing) {
            mark
            words
                .frame(maxWidth: .infinity, alignment: .leading)
            controls
        }
        .padding(SettingsLayout.rowInsets)
        .frame(minHeight: SettingsLayout.rowHeight)
        .frameProbe(probe)
    }

    @ViewBuilder private var words: some View {
        if let caption {
            VStack(alignment: .leading, spacing: 0) {
                name
                Text(verbatim: caption)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frameProbe(probe + ".caption")
            }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel(title)
            .accessibilityValue(caption)
        } else {
            name.accessibilityHidden(true)
        }
    }

    private var name: some View {
        Text(verbatim: title)
            .sightType(.body)
            .foregroundStyle(SightColor.ink)
            .fixedSize(horizontal: false, vertical: true)
            .frameProbe(probe + ".name")
    }
}

extension SettingsRow where Mark == EmptyView {
    /// Makes a row with no mark.
    init(title: String, caption: String? = nil, probe: String, @ViewBuilder controls: () -> Controls) {
        self.init(title: title, caption: caption, probe: probe, mark: { EmptyView() }, controls: controls)
    }
}
