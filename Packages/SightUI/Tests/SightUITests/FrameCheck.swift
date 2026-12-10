// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightUI
import SwiftUI
import Testing

/// Renders a view as the previews draw it and reports where its named parts were laid out.
@MainActor
enum FrameCheck {
    /// The rectangles of the parts named with `frameProbe(_:)`, in the content's coordinates, after one render. The
    /// width is the content's, or Glance's whole width for the chrome.
    static func rects(
        of view: some View,
        scheme: ColorScheme = .light,
        width: CGFloat = GlanceLayout.contentWidth
    ) -> [String: CGRect] {
        let box = RectBox()
        let probed = GlancePreviewFrame(scheme: scheme, width: width) { view }
            .environment(\.frameProbesEnabled, true)
            .onPreferenceChange(FrameProbe.Key.self) { box.set($0) }
        let renderer = ImageRenderer(content: probed)
        _ = renderer.cgImage
        return box.rects
    }

    /// The whole rendered size of a view, in points.
    static func size(
        of view: some View,
        scheme: ColorScheme = .light,
        width: CGFloat = GlanceLayout.contentWidth
    ) -> CGSize {
        let renderer = ImageRenderer(content: GlancePreviewFrame(scheme: scheme, width: width) { view })
        renderer.scale = 1
        guard let image = renderer.cgImage else { return .zero }
        return CGSize(width: image.width, height: image.height)
    }
}

/// Holds what the preference reported. The render runs on the main actor; the lock keeps the type honest.
private final class RectBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [String: CGRect] = [:]

    var rects: [String: CGRect] {
        lock.withLock { stored }
    }

    func set(_ rects: [String: CGRect]) {
        lock.withLock { stored = rects }
    }
}

/// Compares a rectangle with the frame's numbers within a tolerance, and says which part and which edge differ.
///
/// `left` and `top` are the rectangle's origin; `right` is its far edge.
func expectRect(
    _ rects: [String: CGRect],
    _ name: String,
    left: CGFloat? = nil,
    top: CGFloat? = nil,
    width: CGFloat? = nil,
    height: CGFloat? = nil,
    right: CGFloat? = nil,
    tolerance: CGFloat = 0.5,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    guard let rect = rects[name] else {
        Issue.record("No part named \(name) was laid out", sourceLocation: sourceLocation)
        return
    }
    let edges: [String: (expected: CGFloat?, actual: CGFloat)] = [
        "left": (left, rect.minX),
        "top": (top, rect.minY),
        "width": (width, rect.width),
        "height": (height, rect.height),
        "right": (right, rect.maxX),
    ]
    for (edge, value) in edges.sorted(by: { $0.key < $1.key }) {
        guard let expected = value.expected else { continue }
        #expect(
            abs(value.actual - expected) <= tolerance,
            "\(name).\(edge) is \(value.actual), the frame says \(expected)",
            sourceLocation: sourceLocation
        )
    }
}
