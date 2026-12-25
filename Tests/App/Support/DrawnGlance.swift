// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI

/// Where the named parts of a view stand when it is drawn now, by the names that the views give them
/// (`frameProbe(_:)`). It is drawn off the screen and shown to nobody.
///
/// Given the root view that Glance's panel hosts, it tells what the app gives that view, and not what the feed holds: a
/// value that the app's own code does not hand on is missing here.
@MainActor
enum DrawnGlance {
    /// Takes what the views report as they are laid out.
    private final class Report {
        var parts: [String: CGRect] = [:]
    }

    /// The parts of a view as wide as Glance, or as wide as it is told to be.
    static func parts(of view: some View, width: CGFloat = GlanceWindow.width) -> [String: CGRect] {
        let report = Report()
        let renderer = ImageRenderer(content: view
            .frame(width: width)
            .fixedSize(horizontal: false, vertical: true)
            .coordinateSpace(.named(FrameProbe.space))
            .environment(\.frameProbesEnabled, true)
            .onPreferenceChange(FrameProbe.Key.self) { parts in
                // Reported while it is drawn, which is here.
                MainActor.assumeIsolated { report.parts = parts }
            })
        _ = renderer.cgImage
        return report.parts
    }

    /// How large a sentence stands in Glance's header, which tells one sentence from another.
    static func size(ofSentence sentence: String) -> CGSize? {
        let header = GlanceHeader(
            status: GlanceStatus(sentence: sentence, detail: nil),
            meter: MeterPicture(cpu: 0, memory: 0, network: 0, agents: 0)
        )
        return parts(of: header, width: GlanceLayout.contentWidth)["header.sentence"]?.size
    }
}
