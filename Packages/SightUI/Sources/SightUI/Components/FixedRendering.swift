// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

extension EnvironmentValues {
    /// Whether to draw for Increase Contrast. `nil` follows the system's setting; previews and frame checks set
    /// `false`, so a render does not depend on the Mac that draws it. SwiftUI's own value cannot be set.
    @Entry var sightIncreasedContrast: Bool?

    /// Whether to draw for Reduce Transparency. `nil` follows the system's setting; previews and frame checks set
    /// `false`. SwiftUI's own value cannot be set.
    @Entry var sightReducedTransparency: Bool?
}

extension View {
    /// Whether the view draws for Increase Contrast: the override when one is set, otherwise the system's setting.
    func increasedContrast(_ override: Bool?, system: ColorSchemeContrast) -> Bool {
        override ?? (system == .increased)
    }
}

/// Every setting a render reads, fixed, so previews and frame checks draw the same on any Mac
/// (`docs/engineering/views.md` §5.2 lists what can still come from the Mac).
struct FixedRendering: ViewModifier {
    let scheme: ColorScheme

    /// US English, the base localization, in a fixed time zone, with temperatures in degrees Celsius as the frames have
    /// them. (US English alone would write Fahrenheit.)
    nonisolated static let formatter = SightFormatter(
        locale: Locale(identifier: "en_US@mu=celsius"),
        calendar: Calendar(identifier: .gregorian),
        timeZone: TimeZone(identifier: "UTC") ?? .gmt
    )

    func body(content: Content) -> some View {
        content
            .environment(\.colorScheme, scheme)
            .environment(\.sightIncreasedContrast, false)
            .environment(\.sightReducedTransparency, false)
            .environment(\.dynamicTypeSize, .large)
            .environment(\.legibilityWeight, .regular)
            .environment(\.layoutDirection, .leftToRight)
            .environment(\.locale, Self.formatter.locale)
            .environment(\.calendar, Self.formatter.calendar)
            .environment(\.timeZone, Self.formatter.timeZone)
            .environment(\.controlActiveState, .key)
            .environment(\.isEnabled, true)
            .environment(\.givesReadingFocus, false)
            .environment(\.drawsSystemControls, false)
            .environment(\.sightFormatter, Self.formatter)
            // The Mac's first language otherwise decides how far apart letters stand.
            .typesettingLanguage(Self.formatter.locale.language)
    }
}
