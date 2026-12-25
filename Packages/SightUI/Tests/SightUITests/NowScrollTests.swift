// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightUI
import SwiftUI
import Testing

/// The Now page in a window, where it stands in a scroll view, which no image draws (docs/engineering/views.md §5.1,
/// §16.4): a page that fits stands as the images show it, and one that does not scrolls whole.
///
/// Each test makes the setting for scroll bars, in a process of its own (an exit test): a bar that always shows takes
/// its width from what scrolls.
@MainActor
struct NowScrollTests {
    /// The parts that stand around the section in an image, and not in the section itself.
    private static let around: Set<String> = ["content", "detail", "detail.line"]

    @Test(arguments: ScrollBars.allCases)
    func `a page that fits stands as it does with no scroll view, the vitals at the bottom`(bars: ScrollBars) async {
        await #expect(processExitsWith: .success) { [bars] in
            alarm(600)
            bars.set()
            try await Self.checkWhatFits()
        }
    }

    @Test(arguments: ScrollBars.allCases)
    func `a page taller than its room scrolls whole, and the bar covers nothing`(bars: ScrollBars) async {
        await #expect(processExitsWith: .success) { [bars] in
            alarm(600)
            bars.set()
            try await Self.checkWhatScrolls(bars)
        }
    }

    static func checkWhatFits() throws {
        for size in [NowPreviewContent.first, NowPreviewContent.minimum] {
            let shot = NowPreviewContent.Shot(page: NowSamples.calm, size: size)
            let drawn = WindowCheck.rects(of: NowPreviewContent.content(shot)).filter { !around.contains($0.key) }
            let hosted = hosted(shot)
            #expect(!drawn.isEmpty && Set(hosted.keys) == Set(drawn.keys))
            for (name, rect) in drawn {
                let actual = try #require(hosted[name], "\(name) was not laid out")
                #expect(agree(actual, rect), "\(name) is \(actual), not \(rect)")
            }
        }
    }

    static func checkWhatScrolls(_ bars: ScrollBars) throws {
        let shot = NowPreviewContent.Shot(page: NowSamples.veryMuch, size: NowPreviewContent.minimum)
        let whole = WindowCheck.rects(of: NowPreviewContent.whole(shot)).filter { !around.contains($0.key) }
        let rects = hosted(shot)
        #expect(Set(rects.keys) == Set(whole.keys))
        let vitals = try #require(rects["vitals"])
        try #require(vitals.maxY > shot.size.height, "cannot tell: the page fits")
        if bars == .always {
            try #require(vitals.maxX < shot.size.width - 30, "cannot tell: no scroll bar took any width")
        }
        for (name, rect) in rects where name != "region" {
            #expect(rect.maxX <= vitals.maxX + 0.5, "\(name) is under the scroll bar")
        }
        // The card keeps its width, and no figure of a vital is narrower: a line of the last minute gives way.
        #expect(rects["card"]?.width == NowLayout.cardWidth)
        for name in ["tile.0.value", "tile.1.value", "tile.2.received", "tile.2.sent", "tile.3.value"] {
            let (one, other) = try (#require(rects[name]), #require(whole[name]))
            #expect(abs(one.width - other.width) <= 0.5, "\(name) is \(one.width) wide, not \(other.width)")
        }
    }

    /// Where the parts stand in a window that is never shown, from the top of the section.
    private static func hosted(_ shot: NowPreviewContent.Shot) -> [String: CGRect] {
        let box = RectBox()
        let section = NowPreviewContent.section(shot)
            .environment(\.frameProbesEnabled, true)
            .coordinateSpace(.named(FrameProbe.space))
            .onPreferenceChange(FrameProbe.Key.self) { box.set($0) }
        let tree = AccessibilityTree(section, size: shot.size)
        return withExtendedLifetime(tree) { box.rects }
    }

    private static func agree(_ one: CGRect, _ other: CGRect) -> Bool {
        abs(one.minX - other.minX) <= 0.5 && abs(one.minY - other.minY) <= 0.5
            && abs(one.width - other.width) <= 0.5 && abs(one.height - other.height) <= 0.5
    }
}
