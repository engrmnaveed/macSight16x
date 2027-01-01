// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// Glance whole, as its panel shows it (docs/engineering/views.md §6.11): the strip or a dropdown in the same chrome,
/// each at its own height, which is what the panel takes, up to the popover's 640 pt.
@MainActor
struct GlanceViewTests {
    static let actions = GlanceActions(
        tiles: Set(GlanceVitalsTile.Kind.allCases),
        onSelectTile: { _ in },
        onBack: {},
        onOpenWindow: { _ in }
    )

    static func glance(
        _ content: GlanceContent,
        limit: CGFloat = GlanceWindow.maximumHeight,
        actions: GlanceActions = actions
    ) -> GlanceView<EmptyView> {
        GlanceView(content, heightLimit: limit, actions: actions)
    }

    static let strip = GlanceContent.strip(GlanceSamples.firstRun)
    static let cpu = GlanceContent.dropdown(.cpu(DropdownSamples.cpu))
    static let memory = GlanceContent.dropdown(.memory(DropdownSamples.memory))
    static let network = GlanceContent.dropdown(.network(NetworkDropdownSamples.network))
    static let disk = GlanceContent.dropdown(.disk(DiskDropdownSamples.disk))
    static let battery = GlanceContent.dropdown(.battery(BatteryDropdownSamples.battery))

    // MARK: Its size, state by state

    @Test func `the demo subtitle fits the strip and each dropdown without displacing the footer`() throws {
        for content in [Self.strip, Self.cpu, Self.memory, Self.network, Self.disk, Self.battery] {
            let view = Self.glance(content, limit: 400).environment(\.sightDemoNotice, FirstRunSamples.demoMode)
            let parts = GlanceChromeTests.rects(of: view, scheme: .dark)
            let notice = try #require(parts["demo.notice"])
            #expect(try #require(parts["chrome.content"]).contains(notice))
            #expect(try #require(parts["chrome"]).height <= 400)
            #expect(try #require(parts["footer"]).maxY <= 400 - GlanceWindow.rim)
        }
    }

    @Test func `the limit is the popover's 640`() {
        #expect(GlanceWindow.maximumHeight == 640)
    }

    /// The strip's 190; a dropdown with every row closed, its own height: the content's (CPU 557, memory 518, network
    /// 243, disk with two volumes 504, battery with every row 491), the footer's 45 with its line, and the rim's 12.
    @Test(arguments: [ColorScheme.light, .dark])
    func `the panel takes the strip's height, then the dropdown's`(scheme: ColorScheme) {
        let size = { GlanceChromeTests.size(of: Self.glance($0), scheme: scheme) }
        #expect(size(Self.strip) == CGSize(width: 360, height: GlanceChromeTests.inAppHeight))
        #expect(size(Self.cpu) == CGSize(width: 360, height: 557 + 45 + 12))
        #expect(size(Self.memory) == CGSize(width: 360, height: 518 + 45 + 12))
        #expect(size(Self.network) == CGSize(width: 360, height: 243 + 45 + 12))
        #expect(size(Self.disk) == CGSize(width: 360, height: 504 + 45 + 12))
        #expect(size(Self.battery) == CGSize(width: 360, height: 491 + 45 + 12))
    }

    /// With less to show a dropdown is shorter: one volume, or a battery that publishes no condition, as the demo's, or
    /// no maximum capacity either.
    @Test func `a dropdown with fewer rows takes less height`() {
        let size = { GlanceChromeTests.size(of: Self.glance(.dropdown($0)), scheme: .dark) }
        let disk = DiskDropdownSamples.disk
        let oneVolume = DiskDropdown(
            read: disk.read,
            write: disk.write,
            volumes: .known([DiskDropdownSamples.macintoshHD]),
            topUsers: disk.topUsers,
            now: disk.now
        )
        let battery = BatteryDropdownSamples.battery
        let withCapacity = { (capacity: VitalMetric?) in
            BatteryDropdown(
                charge: battery.charge,
                state: battery.state,
                timeToEmpty: .known(BatteryDropdownSamples.timeToEmpty),
                maximumCapacity: capacity,
                topUsers: battery.topUsers,
                now: battery.now
            )
        }
        #expect(size(.disk(oneVolume)) == CGSize(width: 360, height: 512))
        #expect(size(.battery(withCapacity(battery.maximumCapacity))) == CGSize(width: 360, height: 520))
        #expect(size(.battery(withCapacity(nil))) == CGSize(width: 360, height: 492))
    }

    /// On a display with less room Glance stops at its limit, rim included, and its header and footer are inside it.
    @Test(arguments: [613, 540, 400] as [CGFloat])
    func `a dropdown taller than the limit stops at it, rim and footer included`(limit: CGFloat) {
        let glance = Self.glance(Self.cpu, limit: limit)
        #expect(GlanceChromeTests.size(of: glance, scheme: .dark) == CGSize(width: 360, height: limit))
        let rects = GlanceChromeTests.rects(of: glance, scheme: .dark)
        expectRect(rects, "header", left: 6, top: 6, width: 348, height: 56)
        expectRect(rects, "footer", left: 6, top: limit - 6 - 44, width: 348, height: 44)
    }

    /// The limit is the rim's too, so the content has 628 of the 640: with a row open the CPU dropdown, 754 whole,
    /// scrolls there.
    @Test func `with a row open the CPU dropdown fills the 640 and no more`() {
        let content = GlanceChrome {
            CPUDropdownView(DropdownSamples.cpu, open: DropdownSamples.cpuOpen, onBack: {}, onOpenSystem: {})
        }
        let size = { (limit: CGFloat) in
            GlanceChromeTests.size(of: content.environment(\.dropdownHeightLimit, limit), scheme: .dark)
        }
        #expect(size(.infinity) == CGSize(width: 360, height: 754))
        #expect(size(GlanceWindow.maximumHeight - 2 * GlanceWindow.rim) == CGSize(width: 360, height: 640))
    }

    // MARK: What it shows

    @Test func `a dropdown takes the strip's place, with a back button and Open System`() {
        // Drawn with no limit: a region that scrolls does not render into an image, and the strip stands in one.
        let strip = GlanceChromeTests.rects(of: Self.glance(Self.strip, limit: .infinity), scheme: .light)
        #expect(strip["strip"] != nil && strip["footer.openApp"] != nil)
        #expect(strip["header.back"] == nil && strip["footer.openSystem"] == nil)
        for content in [Self.cpu, Self.memory, Self.network, Self.disk, Self.battery] {
            let rects = GlanceChromeTests.rects(of: Self.glance(content), scheme: .light)
            #expect(rects["strip"] == nil && rects["footer.openApp"] == nil)
            expectRect(rects, "header.back", left: 6 + 8, top: 6 + 14, width: 28, height: 28)
            expectRect(rects, "footer.openSystem", height: 28, right: 6 + 340, tolerance: 1)
        }
    }

    @Test func `with no window to open neither has a footer`() {
        let actions = GlanceActions(tiles: [], onSelectTile: { _ in }, onBack: {}, onOpenWindow: nil)
        for content in [Self.strip, Self.cpu, Self.memory, Self.network, Self.disk, Self.battery] {
            let rects = GlanceChromeTests.rects(of: Self.glance(content, actions: actions), scheme: .light)
            #expect(rects["footer"] == nil)
        }
    }

    /// Making tiles buttons moves nothing and draws nothing until the pointer is over one: the strip is the one the
    /// frames were compared with, pixel for pixel.
    @Test(arguments: [ColorScheme.light, .dark])
    func `tiles that are buttons draw as the readouts do`(scheme: ColorScheme) throws {
        let draw = { (view: AnyView) in
            try ReferenceImages.image(
                of: GlancePreviewFrame(scheme: scheme, width: GlanceWindow.width) { view },
                drawing: .coreGraphics
            )
        }
        let buttons = try draw(AnyView(Self.glance(Self.strip, limit: .infinity)))
        let readouts = try draw(AnyView(GlancePreviewContent.inApp()))
        let comparison = Comparison(readouts, buttons)
        #expect(comparison.sameSize && comparison.largestDifference == 0, "\(comparison.summary)")
    }

    // MARK: Drawn twice

    /// Nothing in Glance depends on the time, an animation, the pointer or a load that ends later, with the strip or a
    /// dropdown in it. A dropdown is drawn whole: a region that scrolls does not render into an image.
    @Test(arguments: ["strip", "cpu", "memory", "network", "disk", "battery"], [ColorScheme.light, .dark])
    func `drawing Glance twice gives the same pixels`(name: String, scheme: ColorScheme) throws {
        let content = switch name {
        case "strip": Self.strip
        case "cpu": Self.cpu
        case "memory": Self.memory
        case "network": Self.network
        case "disk": Self.disk
        default: Self.battery
        }
        let draw = {
            try ReferenceImages.image(
                of: GlancePreviewFrame(scheme: scheme, width: GlanceWindow.width) {
                    Self.glance(content, limit: .infinity)
                },
                drawing: .coreGraphics
            )
        }
        _ = try draw()
        let (first, second) = try (draw(), draw())
        #expect(try !#require(Pixels(first)).isUniform, "nothing was drawn")
        let comparison = Comparison(first, second)
        #expect(comparison.sameSize && comparison.largestDifference == 0, "\(comparison.summary)")
    }

    // MARK: Hanging from the panel's top

    /// Asked what it needs, Glance answers with its own height; given a panel of another height, it stays at the top,
    /// whole, and does not move to the middle.
    @Test(arguments: [nil, 120, 190, 700] as [CGFloat?])
    func `it hangs from the top of whatever height it is given`(height: CGFloat?) {
        let hung = GlanceHanger(onHeightChange: { _ in }, content: { Self.glance(Self.strip) })
        let rects = GlanceChromeTests.rects(
            of: hung.frame(height: height, alignment: .top).frameProbe("panel"),
            scheme: .light
        )
        expectRect(rects, "panel", top: 0, height: height ?? GlanceChromeTests.inAppHeight)
        expectRect(rects, "chrome", left: 0, top: 0, width: 360, height: GlanceChromeTests.inAppHeight)
    }

    /// The panel is told the height as Glance first shows, at each swap and when a limit changes it, and not when
    /// nothing changed.
    @Test func `it reports its height when that changes, and only then`() {
        final class Heights {
            var reported: [CGFloat] = []
        }
        let heights = Heights()
        let hung = { (content: GlanceContent, limit: CGFloat) in
            GlancePreviewFrame(scheme: .dark, width: GlanceWindow.width) {
                GlanceHanger(
                    onHeightChange: { heights.reported.append($0) },
                    content: { Self.glance(content, limit: limit) }
                )
            }
        }
        let renderer = HostedProcess.renderer(of: hung(Self.strip, 640))
        _ = renderer.cgImage
        let steps: [(GlanceContent, CGFloat)] = [
            (Self.strip, 640), (Self.cpu, 640), (Self.cpu, 640), (Self.cpu, 500), (Self.strip, 640), (Self.memory, 640),
        ]
        for (content, limit) in steps {
            renderer.content = hung(content, limit)
            _ = renderer.cgImage
        }
        #expect(heights.reported == [190, 614, 500, 190, 575])
    }

    /// Any real height is taken as given; no height, or one no display has, asks for the content's own.
    @Test func `an offer no display has asks for Glance's own height`() {
        #expect(HangingLayout.unlimited > 10000)
        let hung = GlanceHanger(onHeightChange: { _ in }, content: { Self.glance(Self.strip) })
        for (offered, height) in [(CGFloat.greatestFiniteMagnitude, 190), (.infinity, 190), (400, 400)] {
            let renderer = HostedProcess.renderer(of: hung)
            renderer.scale = 1
            renderer.proposedSize = ProposedViewSize(width: GlanceWindow.width, height: offered)
            #expect(renderer.cgImage?.height == height, "offered \(offered)")
        }
    }
}
