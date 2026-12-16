// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// Where the ledger cuts text, and where it never does (views.md §15.3, the fix round): a number, an address and a host
/// that a person needs to read are wrapped onto more lines, never cut; words wrap to two lines and then lose their end;
/// a service's owner is the first thing to give way on its line. Each is read from a render at the first window and at
/// the smallest, against what the same text takes when nothing cuts it, so that none of it depends on a reference
/// image.
@MainActor
struct NetworkWrapTests {
    /// The reviewer's host: a registrable domain of 53 characters under a subdomain, 58 in all.
    nonisolated static let longHost = "login.a-very-long-registrable-domain-name-for-tests.example"

    /// A host SightExplain can hand over: 40 characters, its longest.
    nonisolated static let boundedHost = "accounts.google.com.verify-login.example"

    /// A host of more than four lines at the smallest window.
    static let veryLongHost = "a-very-long-subdomain-label.another-very-long-subdomain-label."
        + "yet-another-very-long-label.and-more-labels-before-the-end.final-registrable-domain-for-tests.example"

    /// A full IPv6 address, and one in brackets with a port, as `SightNet` writes them.
    static let ipv6 = "2001:0db8:85a3:0000:0000:8a2e:0370:7334"
    static let bracketed = "[2001:0db8:85a3:0000:0000:8a2e:0370:7334]:65535"

    private func draw(_ ledger: NetworkLedger, size: CGSize) throws -> (rects: [String: CGRect], pixels: Pixels) {
        let view = NetworkPreviewContent.content(.ledger(ledger), size: size)
        return try (WindowCheck.rects(of: view), WindowCheck.pixels(of: view, scheme: .light))
    }

    private let background = rgba(.surface1, .light)

    // MARK: What each kind of text may do

    /// Words wrap to two lines and are cut at their end; a host wraps to four and is cut at its head; an address has no
    /// limit and is never cut.
    @Test func `each kind of text has its lines and its cut`() {
        #expect(NetworkStyle.lines(.words) == 2 && NetworkStyle.lines(.host) == 4)
        #expect(NetworkStyle.lines(.address) == nil)
        #expect(NetworkStyle.truncation(.words) == .tail && NetworkStyle.truncation(.host) == .head)
        #expect(NetworkStyle.title(.words).type == .body && NetworkStyle.title(.host).type == .data)
        #expect(NetworkStyle.title(.address).lineHeight == 16 && NetworkStyle.title(.words).lineHeight == 18)
        #expect(NetworkStyle.detail(.words) == .caption && NetworkStyle.detail(.address) == .dataSmall)
        #expect(NetworkStyle.detail(.host) == .dataSmall)
    }

    // MARK: A host wraps before it is cut

    /// A host takes as many lines as it needs, up to four, before anything is cut: drawn as tall as the same text is
    /// with no limit, so nothing of it is gone, its first glyph is the host's own and what is drawn ends with the
    /// host's end. SightExplain hands over at most 40 characters, which is three lines at the smallest window.
    @Test(arguments: [longHost, boundedHost])
    func `a host wraps onto more lines before it is cut`(host: String) throws {
        let ledger = NetworkTextCheck.place(title: host, .host, detail: nil)
        for (size, service) in NetworkTextCheck.sizes {
            let (rects, pixels) = try draw(ledger, size: size)
            let title = try #require(rects["row.0.title"])
            let natural = NetworkTextCheck.naturalHeight(host, type: .data, lineHeight: 16, width: service)
            #expect(natural <= 64, "four lines or fewer at \(service): \(natural)")
            #expect(abs(title.height - natural) <= 0.5, "\(host) at \(service) is \(title.height), whole is \(natural)")
            #expect(title.width <= service + 0.5)
            let bands = NetworkTextCheck.bands(of: title, lineHeight: 16)
            let first = try #require(NetworkTextCheck.ends(pixels, band: bands.first, background: background))
            let last = try #require(NetworkTextCheck.ends(pixels, band: bands.last, background: background))
            #expect(first.start >= 8, "the first glyph is the host's own, not an ellipsis: \(first.start)")
            #expect(last.end >= 8, "what is drawn ends with the host's end: \(last.end)")
        }
        let narrow = try draw(ledger, size: NetworkPreviewContent.minimum)
        #expect(try #require(narrow.rects["row.0.title"]).height >= 32, "it wrapped at the smallest window")
    }

    /// Past four lines a host is cut at its head, which the text system does by keeping its first line and the end of
    /// the host after an ellipsis at the start of the last: the last glyph drawn is still the host's end.
    @Test func `past four lines a host is cut, and what is drawn ends with the host's end`() throws {
        let ledger = NetworkTextCheck.place(title: Self.veryLongHost, .host, detail: nil)
        let (size, service) = NetworkTextCheck.sizes[1]
        let (rects, pixels) = try draw(ledger, size: size)
        let title = try #require(rects["row.0.title"])
        let natural = NetworkTextCheck.naturalHeight(Self.veryLongHost, type: .data, lineHeight: 16, width: service)
        #expect(natural > 64, "more than four lines whole: \(natural)")
        #expect(abs(title.height - 64) <= 0.5, "four lines: \(title.height)")
        let bands = NetworkTextCheck.bands(of: title, lineHeight: 16)
        let last = try #require(NetworkTextCheck.ends(pixels, band: bands.last, background: background))
        #expect(last.end >= 8, "ends with the host's end: \(last.end)")
        #expect(last.start > 0 && last.start <= 4, "the last line starts with the ellipsis: \(last.start)")
    }

    // MARK: An address is never cut

    /// A full IPv6 address as a title, and one in brackets with a port as a second line, take the lines they need and
    /// are cut nowhere: as tall as with no limit at the first window and at the smallest, wrapped by character, the
    /// first glyph and the last the address's own. Truncated at either end, the drawn text would be shorter.
    @Test func `an address is wrapped by character and never cut`() throws {
        let title = NetworkTextCheck.place(title: Self.ipv6, .address, detail: "An address with no name.")
        let second = NetworkTextCheck.place(
            title: "Another account on this Mac", .words, detail: Self.bracketed, .address
        )
        for (size, service) in NetworkTextCheck.sizes {
            let long = try draw(title, size: size)
            let rect = try #require(long.rects["row.0.title"])
            let whole = NetworkTextCheck.naturalHeight(Self.ipv6, type: .data, lineHeight: 16, width: service)
            #expect(abs(rect.height - whole) <= 0.5, "the address as a title at \(service): \(rect.height) of \(whole)")
            #expect(whole >= 32, "wider than the column on one line")
            try expectWhole(rect, in: long.pixels, lineHeight: 16)

            let port = try draw(second, size: size)
            let detail = try #require(port.rects["row.0.detail"])
            let height = NetworkTextCheck.naturalHeight(
                Self.bracketed, type: .dataSmall, lineHeight: 14, width: service
            )
            #expect(abs(detail.height - height) <= 0.5, "the address as a second line: \(detail.height) of \(height)")
            #expect(height >= 28 && height <= 42, "two lines at the first window, three at the smallest: \(height)")
            try expectWhole(detail, in: port.pixels, lineHeight: 14)
        }
        let narrow = try draw(second, size: NetworkPreviewContent.minimum)
        let height = try #require(narrow.rects["row.0.detail"]).height
        #expect(abs(height - 42) <= 0.5, "three lines at the smallest window: two cannot hold it: \(height)")
    }

    /// The first glyph of a drawn address is a digit or a bracket and its last a digit, not an ellipsis.
    private func expectWhole(_ rect: CGRect, in pixels: Pixels, lineHeight: CGFloat) throws {
        let bands = NetworkTextCheck.bands(of: rect, lineHeight: lineHeight)
        let first = try #require(NetworkTextCheck.ends(pixels, band: bands.first, background: background))
        let last = try #require(NetworkTextCheck.ends(pixels, band: bands.last, background: background))
        #expect(first.start >= 7, "the first glyph is the address's own: \(first.start)")
        #expect(last.end >= 7, "the last glyph is the address's own: \(last.end)")
    }

    // MARK: Words wrap to two lines

    /// A second line in words wraps to a second line before it loses its end: the browsers' "Not kept" explanation at
    /// the smallest window is two lines, whole; one longer than two lines is cut at its end.
    @Test func `a second line in words wraps to two lines, then is cut at its end`() throws {
        let words = "Sight doesn't keep where browsers connect."
        let ledger = NetworkTextCheck.place(title: "Not kept", .words, detail: words)
        for (size, service) in NetworkTextCheck.sizes {
            let (rects, _) = try draw(ledger, size: size)
            let detail = try #require(rects["row.0.detail"])
            let whole = NetworkTextCheck.naturalHeight(words, type: .caption, lineHeight: 14, width: service)
            #expect(whole <= 28, "two lines at most at \(service)")
            #expect(abs(detail.height - whole) <= 0.5, "whole at \(service): \(detail.height) of \(whole)")
        }
        let narrow = try draw(ledger, size: NetworkPreviewContent.minimum)
        let two = try #require(narrow.rects["row.0.detail"]).height
        #expect(abs(two - 28) <= 0.5, "two lines at the smallest window: \(two)")

        let longer = String(repeating: "Sight keeps counts and not where a browser went. ", count: 4)
        let cut = try draw(
            NetworkTextCheck.place(title: "Not kept", .words, detail: longer), size: NetworkPreviewContent.minimum
        )
        let rect = try #require(cut.rects["row.0.detail"])
        #expect(abs(rect.height - 28) <= 0.5, "two lines, then cut: \(rect.height)")
        let ellipsis = try #require(NetworkTextCheck.ends(
            cut.pixels, band: NetworkTextCheck.bands(of: rect, lineHeight: 14).last, background: background
        ))
        #expect(ellipsis.end > 0 && ellipsis.end <= 4, "cut at its end, with the ellipsis last: \(ellipsis.end)")
        #expect(ellipsis.start >= 6, "the last line starts with a letter: \(ellipsis.start)")
    }

    // MARK: A service's owner gives way first

    /// A service's line is cut at its end, so the name stays and the owner goes first: at the smallest window PyPI's
    /// line starts with a letter and ends with an ellipsis. Cut at its head it would start with the ellipsis and lose
    /// the name.
    @Test func `a service's line is cut at its end so the name stays`() throws {
        let pypi = try #require(NetworkSamples.rows.first { $0.id.rawValue == "pypi" })
        let (rects, pixels) = try draw(NetworkLedger(rows: [pypi]), size: NetworkPreviewContent.minimum)
        let line = try #require(rects["row.0.service"])
        #expect(line.width <= NetworkLayout.columns(width: 704)[1] + 0.5)
        let ends = try #require(NetworkTextCheck.ends(pixels, band: line, background: background))
        #expect(ends.start >= 8, "the name's first letter is there: \(ends.start)")
        #expect(ends.end > 0 && ends.end <= 4, "the owner is cut, with the ellipsis last: \(ends.end)")
    }
}
