// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightUI
import SwiftUI
import Testing

/// That no image is drawn with SwiftUI's `accessibilityFocused` in it (docs/engineering/views.md §5.1).
///
/// On macOS 27.0 an image leaves out everything under that modifier: it is not built, laid out or drawn. On 27.2 it is
/// drawn as any view is. So a frame check of a view that has the modifier passes on one release and finds nothing on
/// the other. These tests fail on every release when an image is drawn with it.
@MainActor
struct ReadingFocusTests {
    /// Glance whole with the strip and with each dropdown.
    static let shown: [(name: String, content: GlanceContent)] = [
        ("strip", GlanceViewTests.strip),
        ("cpu", GlanceViewTests.cpu),
        ("memory", GlanceViewTests.memory),
        ("network", GlanceViewTests.network),
        ("disk", GlanceViewTests.disk),
        ("battery", GlanceViewTests.battery),
    ]

    /// An image is drawn without the modifier, and with what stands under it.
    @Test func `an image has no view that can be given VoiceOver's focus`() {
        for (name, content) in Self.shown {
            let part = name == "strip" ? "tile.0.label" : "header.title"
            let rects = GlanceChromeTests.rects(of: GlanceViewTests.glance(content), scheme: .light)
            #expect(rects["readingFocus"] == nil, "\(name) is drawn with the modifier")
            #expect(rects[part] != nil, "\(name): \(part) was not laid out")
        }
    }

    /// Where there is a focus to give, as in a window, the same views have the modifier: the test above does not pass
    /// because nothing reports it.
    @Test func `where there is a focus to give, each of them can be given it`() {
        for (name, content) in Self.shown {
            let view = GlanceViewTests.glance(content).environment(\.givesReadingFocus, true)
            let rects = GlanceChromeTests.rects(of: view, scheme: .light)
            #expect(rects["readingFocus"] != nil, "\(name) cannot be given VoiceOver's focus")
        }
    }

    /// A window sets nothing, so it has what a view finds when nobody has set it.
    @Test func `a window gives the focus without being asked to`() {
        #expect(EnvironmentValues().givesReadingFocus)
    }

    /// SwiftUI's own modifier stands in one source, behind the switch, and the switch is turned off in one place, which
    /// previews and frame checks share.
    @Test func `only one source uses SwiftUI's own modifier, and only one turns the focus off`() throws {
        let folder = GlanceWiringSourceTests.folder
        let files = try FileManager.default.subpathsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".swift") }
        let sources = try files.map { try (file: $0, code: GlanceWiringSourceTests.code($0)) }
        let using = { (text: String) in
            sources.filter { source in source.code.contains { $0.contains(text) } }.map(\.file)
        }
        #expect(using("accessibilityFocused(") == ["Components/ReadingFocus.swift"])
        #expect(using(#".environment(\.givesReadingFocus"#) == ["Components/FixedRendering.swift"])
    }
}
