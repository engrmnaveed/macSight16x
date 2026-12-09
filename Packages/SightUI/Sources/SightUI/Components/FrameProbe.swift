// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// Where named parts of a view were laid out, for tests that check a view's geometry against its frame.
///
/// Off by default, when it adds nothing to the view. A test turns it on with `frameProbesEnabled`, names the
/// coordinate space `FrameProbe.space` on the view it renders, and reads the rectangles through
/// `onPreferenceChange(FrameProbe.Key.self)`.
struct FrameProbe: ViewModifier {
    /// The coordinate space the rectangles are measured in.
    static let space = "sight.frameProbe"

    /// The rectangles of the named parts.
    struct Key: PreferenceKey {
        static let defaultValue: [String: CGRect] = [:]

        static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
            value.merge(nextValue()) { _, new in new }
        }
    }

    let name: String

    @Environment(\.frameProbesEnabled) private var isEnabled

    func body(content: Content) -> some View {
        if isEnabled {
            content.background {
                GeometryReader { proxy in
                    Color.clear.preference(key: Key.self, value: [name: proxy.frame(in: .named(Self.space))])
                }
            }
        } else {
            content
        }
    }
}

extension EnvironmentValues {
    /// Whether `frameProbe(_:)` reports where its view was laid out. Only tests turn it on.
    @Entry var frameProbesEnabled = false
}

extension View {
    /// Reports this view's rectangle under a name when frame probes are on.
    func frameProbe(_ name: String) -> some View {
        modifier(FrameProbe(name: name))
    }
}
