// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The meter as the menu bar will have it, at its real size among stand-ins for other items (E2, "Preview").
///
/// It shows the rows and their order, not this Mac: each row has a level of its own, always the same, so that a row
/// that changes places can be seen to. A row this build cannot light is unlit here too, as it is in the menu bar.
struct MeterPreview: View {
    let arrangement: MeterArrangement

    /// The levels of the mark, each once.
    static let levels = MeterLevels(cpu: 3, memory: 2, network: 4, agents: 1)

    /// The meter for an arrangement.
    static func picture(_ arrangement: MeterArrangement) -> MeterPicture {
        let level = { (row: MeterRow) in arrangement.isListed(row) ? levels[row] : 0 }
        return MeterPicture(
            MeterLevels(cpu: level(.cpu), memory: level(.memory), network: level(.network), agents: level(.agents)),
            showing: arrangement.shown
        )
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SightRadius.radiusMd, style: .continuous)
        HStack(spacing: SettingsLayout.previewSpacing) {
            Spacer(minLength: 0)
            otherItem
            otherItem
            MeterView(Self.picture(arrangement), multiple: 1)
                .frameProbe("preview.meter")
            otherItem
        }
        .padding(.horizontal, SettingsLayout.previewSpacing)
        .frame(height: SettingsLayout.previewHeight)
        .background(SightColor.surface2, in: shape)
        .overlay(shape.strokeBorder(SightColor.line, lineWidth: HairlineDivider.width))
        .frameProbe("preview")
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(SettingsText.preview)
        .accessibilityValue(VitalsText.listing(
            arrangement.listed.filter(arrangement.isShown).map(SettingsText.meterRow)
        ))
    }

    /// Where another app's item would be.
    private var otherItem: some View {
        RoundedRectangle(cornerRadius: SightRadius.radiusXs, style: .continuous)
            .fill(SightColor.cellOff)
            .frame(width: SettingsLayout.previewItem.width, height: SettingsLayout.previewItem.height)
    }
}
