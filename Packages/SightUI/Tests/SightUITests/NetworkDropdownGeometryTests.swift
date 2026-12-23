// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The network dropdown laid out against the numbers of the frame A7c (`docs/design/handoff`).
///
/// From the frame: the content is 348 wide, as Glance's; the header is 56 with a 1 pt line under it, the two rates at
/// its right in 18 pt lines of `body-strong`, one over the other, right-aligned; the chart is the one A7a and A7b have
/// (126 tall: 8 + 14 + 8 + 72 + 2 + 14 + 8); a row is 28 with 12 at the sides; a footer is 44. What the rulings leave
/// out has no part here: the build is 57 + 126 + 1 + 28 + 1 + 30 + 1 + 44 = 288 tall, with no empty band for "Today",
/// "Connected through", the public address or the top users. Sizes the frame fixes are checked to half a point; sizes
/// text sets, to a point.
@MainActor
struct NetworkDropdownGeometryTests {
    /// A dropdown drawn whole, as the previews draw it.
    private func rects(_ view: some View, scheme: ColorScheme = .light) -> [String: CGRect] {
        FrameCheck.rects(of: view.environment(\.dropdownHeightLimit, .infinity), scheme: scheme)
    }

    private func whole(_ model: NetworkDropdown, scheme: ColorScheme = .light) -> [String: CGRect] {
        rects(NetworkDropdownPreviewContent.other(model), scheme: scheme)
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func `the network dropdown matches A7c, region by region`(scheme: ColorScheme) {
        let rects = rects(NetworkDropdownPreviewContent.network(), scheme: scheme)
        expectRect(rects, "header", left: 0, top: 0, width: 348, height: 56)
        expectRect(rects, "header.back", left: 8, top: 14, width: 28, height: 28)
        expectRect(rects, "header.title", left: 48, height: 20, tolerance: 1)
        #expect(rects["header.detail"] == nil, "connected: no second line, no network name")
        // The two 18 pt lines are 36, centered in the 56: 10 above, 10 below, 12 from the right edge.
        expectRect(rects, "header.value", top: 10, height: 36, right: 336, tolerance: 1)
        expectRect(rects, "header.received", top: 10, height: 18, right: 336, tolerance: 1)
        expectRect(rects, "header.sent", top: 28, height: 18, right: 336, tolerance: 1)
        expectRect(rects, "middle", left: 0, top: 57, width: 348)
        // The chart, as A7a and A7b have it.
        expectRect(rects, "chart", left: 0, top: 57, width: 348, height: 126)
        expectRect(rects, "chart.plot", left: 12, top: 87, width: 290, height: 72)
        expectRect(rects, "chart.axis", left: 12, top: 159, width: 324, height: 16, tolerance: 1)
        // A line, then the private address in one 28 pt row, its label 12 in and its address 12 from the right.
        expectRect(rects, "privateAddress", left: 0, top: 184, width: 348, height: 28, tolerance: 1)
        expectRect(rects, "privateAddress.label", left: 12, top: 191, height: 14, tolerance: 1)
        expectRect(rects, "privateAddress.value", top: 191, height: 14, right: 336, tolerance: 1)
        // A line, then the one sentence.
        expectRect(rects, "note", left: 0, top: 213, width: 348, height: 30, tolerance: 1)
        expectRect(rects, "footer", left: 0, top: 244, width: 348, height: 44)
        expectRect(rects, "footer.openSystem", top: 252, height: 28, right: 340, tolerance: 1)
        #expect(FrameCheck.size(of: DropdownPreviewFrame(scheme: scheme) { NetworkDropdownPreviewContent.network() })
            == CGSize(width: 348, height: 288))
    }

    /// Without somewhere to go back to and somewhere to go on, there is neither button.
    @Test func `a dropdown with no callbacks has no back button and no footer`() {
        let view = NetworkDropdownView(NetworkDropdownSamples.network)
        let rects = rects(view)
        #expect(rects["header.back"] == nil)
        #expect(rects["footer"] == nil)
        expectRect(rects, "header.title", left: 12, tolerance: 1)
        #expect(FrameCheck.size(of: view) == CGSize(width: 348, height: 243))
    }

    // MARK: States

    /// Offline gives the header a second line under the name; the other states keep every row's height, so no region
    /// moves when its state changes.
    @Test func `the states take the same rows`() {
        let rects = whole(NetworkDropdownSamples.states)
        // The name over its second line: 20 + 14 = 34, centered in 56.
        expectRect(rects, "header.title", left: 48, top: 11, height: 20, tolerance: 1)
        expectRect(rects, "header.detail", left: 48, top: 31, height: 14, tolerance: 1)
        expectRect(rects, "header.value", top: 10, height: 36, right: 336, tolerance: 1)
        expectRect(rects, "chart", top: 57, height: 126)
        // The address not read yet is a block of the row's value line, 36 wide, never zero width.
        expectRect(rects, "privateAddress", top: 184, height: 28, tolerance: 1)
        expectRect(rects, "privateAddress.value", top: 191, width: 36, height: 14, right: 336, tolerance: 1)
        expectRect(rects, "note", top: 213, height: 30, tolerance: 1)
        #expect(FrameCheck.size(of: DropdownPreviewFrame(scheme: .light) { NetworkDropdownPreviewContent.states() })
            == CGSize(width: 348, height: 288))
    }

    /// "None" is the address's own `data-small`, four characters wide; "Unavailable" is a quiet word in `caption`. The
    /// two are different words of different widths, so one is never drawn for the other.
    @Test(arguments: [
        (NetworkDropdownSamples.noAddress, "None", TypeStyle.dataSmall),
        (NetworkDropdownSamples.unavailable, "Unavailable", TypeStyle.caption),
    ])
    func `a state with a word in the address's place keeps the row`(
        model: NetworkDropdown,
        word: String,
        style: TypeStyle
    ) {
        let rects = whole(model)
        expectRect(rects, "privateAddress", top: 184, height: 28, tolerance: 1)
        expectRect(rects, "privateAddress.value", top: 191, height: 14, right: 336, tolerance: 1)
        expectRect(rects, "privateAddress.value", width: width(Text(verbatim: word).sightType(style)), tolerance: 1)
        expectRect(rects, "note", top: 213, height: 30, tolerance: 1)
    }

    /// An address that only IPv6 gives sits beside the label as any other; the longest in the documentation range
    /// (38 characters) does not fit beside it, and goes under the label with the row a line taller.
    @Test func `an address too long for the row goes under its label`() throws {
        let beside = whole(NetworkDropdownSamples.ipv6Only)
        expectRect(beside, "privateAddress", top: 184, height: 28, tolerance: 1)
        expectRect(beside, "privateAddress.value", height: 14, right: 336, tolerance: 1)

        let under = whole(NetworkDropdownSamples.longest)
        expectRect(under, "privateAddress", top: 184, height: 36, tolerance: 1)
        let (label, value) = try (#require(under["privateAddress.label"]), #require(under["privateAddress.value"]))
        expectRect(under, "privateAddress.label", left: 12, top: 188, height: 14, tolerance: 1)
        expectRect(under, "privateAddress.value", left: 12, top: 202, height: 14, tolerance: 1)
        #expect(value.minY >= label.maxY - 0.5, "under the label, not over it")
        #expect(value.maxX <= 336.5, "the whole address is inside the row, not cut: \(value)")
        expectRect(under, "note", top: 221, tolerance: 1)
    }

    /// Two ports that are up give two lines, one over the other, right-aligned; the label stays on the first.
    @Test func `two addresses take a line each`() {
        let rects = whole(NetworkDropdownSamples.twoPorts)
        expectRect(rects, "privateAddress", top: 184, height: 36, tolerance: 1)
        expectRect(rects, "privateAddress.label", left: 12, top: 188, height: 14, tolerance: 1)
        expectRect(rects, "privateAddress.value", top: 188, height: 28, right: 336, tolerance: 1)
    }

    /// Past 640 pt the middle scrolls between the header and the footer, which stay where they are (A4). Forty ports
    /// are more than a Mac has; the row grows with them, and the dropdown does not.
    @Test func `a dropdown with very many addresses stops at 640 and keeps its header and footer`() {
        let ports = (0 ..< 40).map { NetworkDropdownSamples.port(ipv4: ["192.168.\($0).1"]) }
        let view = NetworkDropdownView(
            NetworkDropdownSamples.dropdown(ports: .known(ports)),
            onBack: {},
            onOpenSystem: {}
        )
        #expect(FrameCheck.size(of: view) == CGSize(width: 348, height: 640))
        let rects = FrameCheck.rects(of: view)
        expectRect(rects, "header", top: 0, height: 56)
        expectRect(rects, "footer", left: 0, top: 596, width: 348, height: 44)
    }

    // MARK: The header

    /// The width a view takes when nothing limits it, in points, from a render at 1×.
    private func width(_ view: some View) -> CGFloat {
        let renderer = HostedProcess.renderer(of: view.fixedSize().modifier(FixedRendering(scheme: .light)))
        renderer.scale = 1
        return CGFloat(renderer.cgImage?.width ?? .max)
    }

    /// The widest a rate can be written: every unit's largest number, and a count of bytes, which is the longest unit.
    private nonisolated static let widestRates: [Double] = [
        0, 1, 999, 888_000, 888_000_000, 888e9, 888e12, 888e15, 9.2e18,
    ]

    /// A rate is never cut, and nothing in the header overlaps another: the name keeps all of its width and the
    /// rates, as wide as they are, keep their 12 pt from it. The dropdown is drawn with its back button, which takes
    /// 36 of the header's room, and with and without the second line.
    @Test(arguments: widestRates)
    func `the widest rates fit the header without being cut`(rate: Double) throws {
        let metric = VitalsFixture.metric(.bytesPerSecond, VitalsFixture.flat(rate))
        let titleWidth = width(Text(verbatim: VitalsText.network).sightType(.heading))
        for isOffline in [false, true] {
            let model = NetworkDropdownSamples.dropdown(
                ports: .known([]),
                isOffline: isOffline,
                received: metric,
                sent: metric
            )
            let rects = whole(model)
            let (back, title) = try (#require(rects["header.back"]), #require(rects["header.title"]))
            let (value, received) = try (#require(rects["header.value"]), #require(rects["header.received"]))
            let sent = try #require(rects["header.sent"])
            let rates = model.rates(VitalsFixture.formatter)
            let (receivedWidth, sentWidth) = (
                width(DropdownRateLine(direction: .received, readout: rates.received)),
                width(DropdownRateLine(direction: .sent, readout: rates.sent))
            )
            let what = "rate \(rate), offline \(isOffline)"
            let gap = SightSpacing.space3
            #expect(abs(received.width - receivedWidth) <= 1, "↓ whole: \(received.width) of \(receivedWidth); \(what)")
            #expect(abs(sent.width - sentWidth) <= 1, "↑ whole: \(sent.width) of \(sentWidth); \(what)")
            #expect(title.width >= titleWidth - 1, "the name is whole: \(title.width), \(titleWidth); \(what)")
            #expect(back.maxX <= title.minX, "the name starts after the back button, \(what)")
            #expect(title.maxX + gap <= value.minX + 0.5, "the rates keep 12 pt from the name, \(what)")
            #expect(value.maxX <= 336.5, "the rates end 12 pt from the edge: \(value.maxX), \(what)")
            #expect(received.maxY <= sent.minY + 0.5, "↓ is over ↑, \(what)")
            if let detail = rects["header.detail"] {
                #expect(detail.maxX + gap <= value.minX + 0.5, "the second line clears the rates, \(what)")
            }
        }
    }

    /// The words and the dash in a rate's place fit as well, beside a second line.
    @Test func `the states' words fit the header`() throws {
        let rects = whole(NetworkDropdownSamples.states)
        let (title, detail) = try (#require(rects["header.title"]), #require(rects["header.detail"]))
        let (value, received) = try (#require(rects["header.value"]), #require(rects["header.received"]))
        #expect(title.width >= width(Text(verbatim: VitalsText.network).sightType(.heading)) - 1)
        #expect(detail.width >= width(Text(verbatim: "Offline").sightType(.caption)) - 1, "Offline is whole")
        #expect(max(title.maxX, detail.maxX) + SightSpacing.space3 <= value.minX + 0.5)
        #expect(received.width > 0)
    }
}
