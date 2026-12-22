// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// A host, an address and a path are never cut, in the list, the path diagram and the facts (views.md §15.8): each
/// takes the lines it needs and what holds it grows. A cut at either end can fall inside the part that says whose a
/// host is, and an ellipsis in an address or a path names another one.
@MainActor
struct ConnectionsWrapTests {
    private let surface1 = rgba(.surface1, .light)
    private let surface2 = rgba(.surface2, .light)

    private func draw(_ view: some View) throws -> (rects: [String: CGRect], pixels: Pixels) {
        try (WindowCheck.rects(of: view), WindowCheck.pixels(of: view, scheme: .light))
    }

    /// The text named `probe` is as tall as `text` is with no limit in `width`, and its first and last glyphs are its
    /// own, not an ellipsis. A node of the path is drawn on `surface-2`, everything else here on `surface-1`.
    private func expectWhole(
        _ probe: String,
        _ text: String,
        _ type: TypeStyle,
        width: CGFloat,
        in drawn: (rects: [String: CGRect], pixels: Pixels)
    ) throws {
        let background = probe.hasPrefix("path.") ? surface2 : surface1
        let rect = try #require(drawn.rects[probe], "\(probe) was not drawn")
        let natural = NetworkTextCheck.naturalHeight(text, type: type, lineHeight: type.lineHeight, width: width)
        #expect(natural >= 2 * type.lineHeight, "\(probe) is wider than its room on one line, or this shows nothing")
        #expect(abs(rect.height - natural) <= 0.5, "\(probe) is \(rect.height) high, whole it is \(natural)")
        #expect(rect.width <= width + 0.5, "\(probe) is \(rect.width) wide in \(width)")
        let bands = NetworkTextCheck.bands(of: rect, lineHeight: type.lineHeight)
        let first = try #require(NetworkTextCheck.ends(drawn.pixels, band: bands.first, background: background))
        let last = try #require(NetworkTextCheck.ends(drawn.pixels, band: bands.last, background: background))
        #expect(first.start >= 7, "\(probe) starts with its own first glyph: \(first.start)")
        #expect(last.end >= 7, "\(probe) ends with its own last glyph: \(last.end)")
    }

    // MARK: The list

    /// Beside the pane at the least width that keeps the host column, where it is narrowest.
    @Test func `a host and an address in the list wrap and the row grows`() throws {
        let list = ConnectionList(
            chips: ConnectionSamples.chips,
            items: [ConnectionSamples.list.items[0]] + ConnectionSamples.everyKind.items,
            now: ConnectionSamples.now
        )
        for width in [ConnectionsLayout.wideWidth, ConnectionPreviewContent.first.width] {
            let size = CGSize(width: width, height: 708)
            let drawn = try draw(ConnectionPreviewContent.content(ConnectionSamples.hold, list: list, size: size))
            let column = try #require(drawn.rects["row.0.host"]).width
            for (place, text) in [(2, ConnectionSamples.longAddress), (3, ConnectionSamples.longHost)] {
                let probe = "row.\(place).host"
                try expectWhole(probe, text, .dataSmall, width: column, in: drawn)
                let host = try #require(drawn.rects[probe]), row = try #require(drawn.rects["row.\(place)"])
                #expect(abs(row.height - (host.height + 8)) <= 0.5, "4 above and below")
            }
        }
    }

    // MARK: The path

    @Test func `nothing in the path is cut at the smallest window`() throws {
        let drawn = try draw(ConnectionPreviewContent.content(
            ConnectionSamples.long, size: ConnectionsReferenceTests.longTall
        ))
        for (part, text) in [
            ("host", ConnectionSamples.longHost), ("address", ConnectionSamples.longAddress),
            ("process", "a-program-with-a-long-name-of-its-own"),
        ] {
            let node = try #require(drawn.rects["path.\(part)"])
            try expectWhole("path.\(part).title", text, .dataSmall, width: node.width - 16, in: drawn)
            let title = try #require(drawn.rects["path.\(part).title"])
            #expect(node.insetBy(dx: 7.5, dy: 3.5).contains(title), "\(part)'s words are inside their node")
        }
        let path = try #require(drawn.rects["path"])
        #expect(abs(path.width - 559) <= 0.5, "the diagram keeps to its room")
        let tallest = try #require(drawn.rects["path.host"])
        #expect(abs(tallest.height - path.height) <= 0.5 && abs(tallest.midY - path.midY) <= 0.5)
    }

    // MARK: The facts

    @Test func `a path, a host and an address wrap in their facts`() throws {
        let drawn = try draw(ConnectionPreviewContent.content(
            ConnectionSamples.long, size: ConnectionsReferenceTests.longTall
        ))
        // 559 in two columns 24 apart, less the label's 112 and 8.
        let width = (559 - 24) / 2 - 120.0
        for (kind, text) in [
            ("process", ConnectionSamples.longPath), ("host", ConnectionSamples.longHost),
            ("addressAndPort", ConnectionSamples.longAddress),
        ] {
            try expectWhole("fact.\(kind).line.0", text, .data, width: width, in: drawn)
        }
        // Every line of the parent chain is drawn, and what the list of parents leaves out is said.
        #expect(drawn.rects["fact.parentChain.line.15"] != nil && drawn.rects["fact.parentChain.line.16"] == nil)
    }

    /// No part of the pane leaves it, whatever its connection says.
    @Test func `every state stays inside the pane at both windows`() throws {
        for connection in ConnectionSamples.states.map(\.connection) {
            for size in [ConnectionPreviewContent.first, ConnectionsReferenceTests.longTall] {
                let rects = WindowCheck.rects(of: ConnectionPreviewContent.content(connection, size: size))
                let pane = try #require(rects["pane"])
                for (name, rect) in rects where name.hasPrefix("fact.") || name.hasPrefix("path") {
                    #expect(rect.minX >= pane.minX + 20.5 && rect.maxX <= pane.maxX - 19.5, "\(name): \(rect)")
                }
            }
        }
    }
}
