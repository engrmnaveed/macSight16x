// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

public extension View {
    /// Sets text in a type style from the design system: its font, its line height, and tabular figures so that
    /// numbers that change do not shift.
    func sightType(_ style: TypeStyle) -> some View {
        sightType(style, lineHeight: style.lineHeight)
    }

    /// Sets text in a type style with a line height of its own, where a frame sets one apart from the token.
    internal func sightType(_ style: TypeStyle, lineHeight: CGFloat) -> some View {
        font(style.font)
            .lineHeight(.exact(points: lineHeight))
            .monospacedDigit()
    }
}

public extension EnvironmentValues {
    /// The formatter for numbers, sizes and times. The app sets one that follows the person's settings; previews
    /// and tests set a fixed one.
    @Entry var sightFormatter = SightFormatter(
        locale: .autoupdatingCurrent,
        calendar: .autoupdatingCurrent,
        timeZone: .autoupdatingCurrent
    )
}
