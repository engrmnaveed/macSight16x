// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// A 1 pt line between regions or rows, in `line`. Decorative: VoiceOver skips it.
public struct HairlineDivider: View {
    /// The width of a hairline: one point, the `line` token's dividers and the 1 px borders of the frames.
    public static let width: CGFloat = 1

    /// The direction the line runs.
    public enum Axis: Sendable {
        case horizontal
        case vertical
    }

    private let axis: Axis

    /// Makes a divider that runs along an axis.
    public init(_ axis: Axis = .horizontal) {
        self.axis = axis
    }

    public var body: some View {
        Rectangle()
            .fill(SightColor.line)
            .frame(width: axis == .vertical ? Self.width : nil, height: axis == .horizontal ? Self.width : nil)
            .accessibilityHidden(true)
    }
}
