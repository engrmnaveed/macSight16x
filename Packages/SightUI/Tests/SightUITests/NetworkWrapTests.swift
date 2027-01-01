// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// Where the ledger cuts text, and where it never does (views.md §15.3, the fix round): a number, an address and a host
/// that a person needs to read wrap without a cut. Words get two lines, or three for a detail under "Not kept".
/// A service's owner is the first thing to give way on its line. Each is read from a render at the first window and at
/// the smallest, against what the same text takes when nothing cuts it, so that none of it depends on a reference
/// image.
@MainActor
struct NetworkWrapTests {
    /// The reviewer's host: a registrable domain of 53 characters under a subdomain, 59 in all.
    nonisolated static let longHost = "login.a-very-long-registrable-domain-name-for-tests.example"

    /// A host of 40 characters, which `SightExplain` once cut hosts to.
    nonisolated static let boundedHost = "accounts.google.com.verify-login.example"

    /// A host that is all registrable domain, 68 characters, one label as long as its registrant chose
    /// (`SentenceName` says a registrable domain may be longer than 40 characters and is then shown whole).
    nonisolated static let wholeDomainHost = "paypal-com-account-verification-secure-login-update-centerxx.example"

    /// A host of 163 characters under several subdomains.
    nonisolated static let veryLongHost = "a-very-long-subdomain-label.another-very-long-subdomain-label."
        + "yet-another-very-long-label.and-more-labels-before-the-end.final-registrable-domain-for-tests.example"

    /// A full IPv6 address, and one in brackets with a port, as `SightNet` writes them.
    static let ipv6 = "2001:0db8:85a3:0000:0000:8a2e:0370:7334"
    static let bracketed = "[2001:0db8:85a3:0000:0000:8a2e:0370:7334]:65535"

    private func draw(_ ledger: NetworkLedger, size: CGSize) throws -> (rects: [String: CGRect], pixels: Pixels) {
        let view = NetworkPreviewContent.content(NetworkSamples.card(ledger), size: size)
        return try (WindowCheck.rects(of: view), WindowCheck.pixels(of: view, scheme: .light))
    }

    private let background = rgba(.surface1, .light)

    // MARK: What each kind of text may do

    /// Words wrap to two lines and are cut at their end; a host and an address have no limit and are never cut.
    @Test func `each kind of text has its lines`() {
        #expect(NetworkStyle.lines(.words) == 2)
        #expect(NetworkStyle.lines(.host) == nil && NetworkStyle.lines(.address) == nil)
        #expect(NetworkStyle.title(.words).type == .body && NetworkStyle.title(.host).type == .data)
        #expect(NetworkStyle.title(.address).lineHeight == 16 && NetworkStyle.title(.words).lineHeight == 18)
        #expect(NetworkStyle.detail(.words) == .caption && NetworkStyle.detail(.address) == .dataSmall)
        #expect(NetworkStyle.detail(.host) == .dataSmall)
    }

    // MARK: A host is never cut

    /// A host has no line limit, as an address has none: a registrable domain can be as long as its registrant chose
    /// (one DNS label up to 63 characters, a domain longer than 40 shown whole), and cutting a host anywhere can cut
    /// inside it. It takes as many lines as it needs and the row grows: drawn as tall as the same text is with no
    /// limit, at the first window and at the smallest, so nothing of it is gone, its first glyph is the host's own and
    /// what is drawn ends with the host's end, not an ellipsis.
    @Test(arguments: [longHost, boundedHost, wholeDomainHost, veryLongHost])
    func `a host is never cut, whatever its length`(host: String) throws {
        let ledger = NetworkTextCheck.place(title: host, .host, detail: nil)
        for (size, service) in NetworkTextCheck.sizes {
            let (rects, pixels) = try draw(ledger, size: size)
            let title = try #require(rects["row.0.title"])
            let natural = NetworkTextCheck.naturalHeight(host, type: .data, lineHeight: 16, width: service)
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

    /// The row of the host that is all registrable domain grows to hold every line of it, with 4 above and below, and
    /// no row is cut short of it: at the smallest window a line holds about 20 characters, the text system breaks
    /// after a hyphen, and the 68 characters take as many lines as `naturalHeight` says.
    @Test func `a row grows to hold a host of any length`() throws {
        for host in [Self.wholeDomainHost, Self.veryLongHost] {
            let ledger = NetworkTextCheck.place(title: host, .host, detail: nil)
            for (size, service) in NetworkTextCheck.sizes {
                let (rects, _) = try draw(ledger, size: size)
                let natural = NetworkTextCheck.naturalHeight(host, type: .data, lineHeight: 16, width: service)
                let row = try #require(rects["row.0"])
                #expect(abs(row.height - max(44, natural + 8)) <= 0.5, "\(host.count) characters at \(service)")
            }
        }
        // Five lines at the smallest window (a row of 88 with no second line), three at the first (56).
        let host = Self.wholeDomainHost
        let first = NetworkTextCheck.sizes[0].service, smallest = NetworkTextCheck.sizes[1].service
        #expect(NetworkTextCheck.naturalHeight(host, type: .data, lineHeight: 16, width: smallest) == 80)
        #expect(NetworkTextCheck.naturalHeight(host, type: .data, lineHeight: 16, width: first) == 48)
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

    // MARK: Words

    @Test func `a web page explanation fits in full by place and by program`() {
        let words = "This may be a web page, so Sight doesn't keep what it was connected to."
        let row = NetworkSamples.Sample(
            id: "web", group: NetworkGroup(kind: .notKept, title: "Not kept"), title: "Not kept", detail: words,
            users: NetworkSamples.users([.other], "Mail"), data: NetworkSamples.notKnown, form: .place,
            titleContent: .words, detailContent: .words
        ).row
        let help = NetworkSpoken.help(row)
        #expect(help.detail == words && NetworkSpoken.row(row).label.contains(words))
        for width: CGFloat in [148, 160] {
            let cell = NetworkServiceCell(row: row, help: help, place: 0).frame(width: width)
            let whole = NetworkTextCheck.naturalHeight(words, type: .caption, lineHeight: 14, width: width)
            #expect(whole == 42)
            expectRect(WindowCheck.rects(of: cell), "row.0.detail", height: whole)
        }
        let mail = NetworkSamples.program("mail", .other, "Mail", title: "Not kept", notes: [words])
        let frames = NetworkProgramGeometryTests.rects(NetworkPrograms(rows: [mail]), width: 704)
        #expect(NetworkLayout.programColumns(width: 704)[1] == 336)
        expectRect(frames, "program.0.note.0", height: 28)
        #expect(NetworkSpoken.program(mail, isOpen: false).label.contains(words))
    }

    /// A second line in words wraps to a second line before it loses its end: the browsers' "Not kept" explanation at
    /// the smallest window is two lines, whole; one longer than two lines is cut at its end.
    @Test func `a second line in words wraps to two lines, then is cut at its end`() throws {
        let words = "Sight doesn't keep what browsers are connected to."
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

    // MARK: An amount is never cut

    /// What was sent to a place Sight does not recognize says so, "At least 999 bytes sent", which is wider than the
    /// column: it wraps and is whole, ending where the column ends, and a place's row holds its two lines at its own
    /// height. An amount that fits stays on one line.
    @Test func `an amount wider than its column wraps and is never cut`() throws {
        let amounts = [
            (NetworkSamples.atLeast("999 bytes sent"), CGFloat(28)), (NetworkSamples.atLeast("999 MB sent"), 14),
            (NetworkSamples.atLeast("999 bytes"), 14), (NetworkSamples.size("999 bytes sent"), 18),
            (NetworkAmount(kind: .nothingSent, text: "Nothing sent yet"), 14),
        ]
        for (amount, height) in amounts {
            let row = NetworkSamples.place(
                "sent",
                "a.example",
                users: NetworkSamples.users([.agent], "Zed"),
                data: amount
            )
            let sample = NetworkLedger(rows: [NetworkRow(
                id: row.id, group: row.group, form: .place, title: row.title, titleContent: .host, detail: nil,
                users: row.users, data: amount, firstSeen: "Seen before", status: .allowed, statusText: "Allowed"
            )])
            for (size, _) in NetworkTextCheck.sizes {
                let (rects, pixels) = try draw(sample, size: size)
                let data = try #require(rects["row.0.data"])
                #expect(abs(data.height - height) <= 0.5, "\(amount.text) is \(data.height) high")
                expectRect(rects, "row.0", height: 44)
                let last = try #require(NetworkTextCheck.inkSpan(
                    pixels, in: NetworkTextCheck.bands(of: data, lineHeight: 14).last, background: background
                ))
                #expect(data.maxX - last.last <= 2, "\(amount.text) ends at the column's edge")
                let ends = try #require(NetworkTextCheck.ends(
                    pixels, band: NetworkTextCheck.bands(of: data, lineHeight: 14).last, background: background
                ))
                #expect(ends.end >= 7, "\(amount.text) ends with its own last letter: \(ends.end)")
            }
        }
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
