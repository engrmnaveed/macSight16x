// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The product's name as its wordmark (design system §2): "16x" in the mono family at weight 500 and "Sight" in the
/// sans family at 600, the same size, on one baseline, a thin space between. It reads as the plain name.
struct SightWordmark: View {
    /// The part before the short name, its space left out.
    static let numeral = String(SightProduct.name.dropLast(SightProduct.shortName.count + 1))

    /// D1: 20 px on 26, which is `title`. The numeral has the size and no token of its own.
    static let numeralStyle = TypeStyle(
        name: "wordmark-numeral",
        family: .mono,
        size: TypeStyle.title.size,
        lineHeight: TypeStyle.title.lineHeight,
        weight: .medium
    )

    var body: some View {
        // The frames' thin space is 0.14 of the size, 2.8 px here: `space-0.5`.
        HStack(alignment: .firstTextBaseline, spacing: SightSpacing.space0_5) {
            Text(verbatim: Self.numeral)
                .sightType(Self.numeralStyle)
            Text(verbatim: SightProduct.shortName)
                .sightType(.title)
        }
        .lineLimit(1)
        .fixedSize()
        .foregroundStyle(SightColor.ink)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(SightProduct.name)
    }
}
