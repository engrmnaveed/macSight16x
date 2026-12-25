// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// One row of a sidebar (`.nav`): the section's symbol and name, 30 pt tall. The help's pages have no symbol, and their
/// names stand where a symbol would.
///
/// Not selected: the symbol and name in `ink` on the sidebar's glass. Selected: `accent-soft` behind it with
/// `radius-md` corners, the symbol in `accent`, the name at weight 500 (`control`); with Increase Contrast, a 1 pt
/// inset `accent` line (tokens.json, `increaseContrast.rules`). Padding across is 8, not the CSS's 10 (off the
/// scale).
struct SidebarRow: View {
    let title: String
    var symbol: String?
    let isSelected: Bool

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.sightIncreasedContrast) private var contrastOverride

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SightRadius.radiusMd, style: .continuous)
        HStack(spacing: SightSpacing.space2) {
            if let symbol {
                Image(systemName: symbol)
                    .font(TypeStyle.body.font)
                    .foregroundStyle(isSelected ? SightColor.accent : SightColor.ink)
                    .frame(width: WindowLayout.sidebarSymbolSide, height: WindowLayout.sidebarSymbolSide)
                    .accessibilityHidden(true)
                    .frameProbe("row.symbol")
            }
            Text(verbatim: title)
                .sightType(isSelected ? .control : .body)
                .foregroundStyle(SightColor.ink)
                .lineLimit(1)
                .frameProbe("row.title")
        }
        .padding(.horizontal, SightSpacing.space2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: WindowLayout.sidebarRowHeight)
        .background {
            if isSelected {
                shape.fill(SightColor.accentSoft)
            }
        }
        .overlay {
            if isSelected, increasedContrast(contrastOverride, system: contrast) {
                shape.strokeBorder(SightColor.accent, lineWidth: HairlineDivider.width)
            }
        }
        .contentShape(shape)
        .accessibilityElement(children: .combine)
        .frameProbe("row")
    }
}
