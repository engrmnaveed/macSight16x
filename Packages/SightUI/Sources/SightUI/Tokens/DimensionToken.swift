// SPDX-License-Identifier: Apache-2.0

import CoreGraphics

/// A spacing, radius or size token from the design system: its name and its value in points.
///
/// The values are generated from `tokens.json` into ``SightSpacing``, ``SightRadius`` and ``SightSize``, whose
/// `all` lists hold these records.
public struct DimensionToken: Sendable, Hashable, Identifiable {
    /// The token's name in `tokens.json`.
    public let name: String

    /// The value in points. A pixel in the design is a point on screen.
    public let value: CGFloat

    /// Creates a token. Only the generated token files create tokens.
    init(name: String, value: CGFloat) {
        self.name = name
        self.value = value
    }

    /// The token's name.
    public var id: String {
        name
    }
}
