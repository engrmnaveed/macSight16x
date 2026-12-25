// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SwiftUI
import Testing

/// Glance as the tests see it drawn.
extension GlanceOnTheSampleDay {
    /// Where the parts of Glance stand as its panel would draw it now, or nothing before it was opened once.
    var drawn: [String: CGRect] {
        controller.shown.map { DrawnGlance.parts(of: $0.hosting.rootView) } ?? [:]
    }

    /// Opens Glance, and calls `look` where its panel would show, before anything else can happen.
    ///
    /// The strip has just been built then, which asked for the first read of the agents. What that read gives is taken
    /// on the main actor, which is at work here, so it is never in yet, however fast the Mac is.
    func open(atFirstFrame look: @escaping @MainActor () -> Void) async throws {
        var frames = 0
        item.onPlaceAsked = {
            frames += 1
            look()
        }
        defer { item.onPlaceAsked = nil }
        try await open()
        try #require(frames == 1)
    }
}
