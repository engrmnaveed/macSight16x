// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// A 1 pt line between regions or rows, in `line`. Decorative: VoiceOver skips it.
public struct HairlineDivider: View {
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
            .frame(width: axis == .vertical ? 1 : nil, height: axis == .horizontal ? 1 : nil)
            .accessibilityHidden(true)
    }
}
