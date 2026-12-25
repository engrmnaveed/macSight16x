// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation
@testable import SightUI
import SwiftUI
import Testing

/// Renders a part of the main window as its previews draw it, at its own size, and reports where its named parts were
/// laid out or what it drew, for the window's frame checks (docs/engineering/views.md §5.1, §7).
@MainActor
enum WindowCheck {
    /// The rectangles of the parts named with `frameProbe(_:)`, in the part's own coordinates, laid out at 2× as the
    /// pixels are drawn, so a rectangle and the pixels sampled from it agree to the pixel. (At 1× a run of text is
    /// laid out to whole points and can be half a point wider than at 2×.)
    static func rects(
        of view: some View,
        scheme: ColorScheme = .light,
        increasedContrast: Bool = false
    ) -> [String: CGRect] {
        let box = WindowRectBox()
        let probed = WindowPreviewFrame(scheme: scheme, increasedContrast: increasedContrast) { view }
            .environment(\.frameProbesEnabled, true)
            .onPreferenceChange(FrameProbe.Key.self) { box.set($0) }
        let renderer = HostedProcess.renderer(of: probed)
        renderer.scale = ReferenceImages.scale
        _ = renderer.cgImage
        return box.rects
    }

    /// The rectangles of the named parts as a window lays them out, in a room of `size` from its top. What scrolls is
    /// there too, where it stands before anybody scrolls, which an image leaves out.
    static func hostedRects(of view: some View, size: CGSize) -> [String: CGRect] {
        Hosted(view, size: size).rects
    }

    /// A view that a window lays out, kept so that a test can scroll it.
    @MainActor
    final class Hosted {
        let tree: AccessibilityTree
        private let box = WindowRectBox()

        /// Hosts a view in a room of `size`, from its top.
        init(_ view: some View, size: CGSize) {
            tree = AccessibilityTree(
                view
                    .coordinateSpace(.named(FrameProbe.space))
                    .environment(\.frameProbesEnabled, true)
                    .onPreferenceChange(FrameProbe.Key.self) { [box] in box.set($0) },
                size: size
            )
        }

        /// The rectangles of the named parts, as they stand now.
        var rects: [String: CGRect] {
            box.rects
        }
    }

    /// The part drawn at 2×.
    static func image(
        of view: some View,
        scheme: ColorScheme,
        increasedContrast: Bool = false,
        drawing: ReferenceImages.Drawing = .gpu
    ) throws -> CGImage {
        try ReferenceImages.image(
            of: WindowPreviewFrame(scheme: scheme, increasedContrast: increasedContrast) { view },
            drawing: drawing
        )
    }

    /// The part's pixels at 2×.
    static func pixels(
        of view: some View,
        scheme: ColorScheme,
        increasedContrast: Bool = false,
        drawing: ReferenceImages.Drawing = .gpu
    ) throws -> Pixels {
        try #require(
            Pixels(image(of: view, scheme: scheme, increasedContrast: increasedContrast, drawing: drawing))
        )
    }
}

/// Holds what the preference reported. The render runs on the main actor; the lock keeps the type honest.
private final class WindowRectBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [String: CGRect] = [:]

    var rects: [String: CGRect] {
        lock.withLock { stored }
    }

    func set(_ rects: [String: CGRect]) {
        lock.withLock { stored = rects }
    }
}
