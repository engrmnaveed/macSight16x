// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// A dropdown whose middle is taller than its room scrolls there, and builds each part no more often than one that
/// fits (docs/engineering/views.md §6.11). `ViewThatFits`, with the middle beside a scroll view of the same middle,
/// built every changed part twice.
@Suite(.serialized)
@MainActor
struct DropdownOverflowTests {
    /// A dropdown of the live models with its first top user's row open, at a second.
    enum Kind: String, CaseIterable {
        case cpu
        case memory
        case disk
        case battery

        @MainActor
        func view(at second: Int) -> AnyView {
            switch self {
            case .cpu:
                AnyView(CPUDropdownView(
                    LiveDropdown.cpu(at: second),
                    open: DropdownSamples.cpuOpen,
                    onBack: {},
                    onOpenSystem: {}
                ))
            case .memory:
                AnyView(MemoryDropdownView(
                    LiveDropdown.memory(at: second),
                    open: DropdownSamples.memoryOpen,
                    onBack: {},
                    onOpenSystem: {}
                ))
            case .disk:
                AnyView(DiskDropdownView(
                    LiveDropdown.disk(at: second),
                    open: DiskDropdownSamples.diskOpen,
                    onBack: {},
                    onOpenSystem: {}
                ))
            case .battery:
                AnyView(BatteryDropdownView(
                    LiveDropdown.battery(at: second),
                    open: BatteryDropdownSamples.open,
                    onBack: {},
                    onOpenSystem: {}
                ))
            }
        }
    }

    /// How many times each part was built over some updates, a model a second given to one renderer after its first
    /// drawing, under a height limit.
    static func builds(_ kind: Kind, limit: CGFloat, updates: Int) -> [DropdownBuilds.Part: Int] {
        let builds = DropdownBuilds()
        let frame = { (second: Int) in
            GlancePreviewFrame(scheme: .dark) { kind.view(at: second) }
                .environment(\.dropdownHeightLimit, limit)
                .environment(\.dropdownBuilds, builds)
        }
        let renderer = HostedProcess.renderer(of: frame(0))
        renderer.scale = 2
        _ = renderer.cgImage
        let first = builds.counts
        for second in 1 ... updates {
            renderer.content = frame(second)
            _ = renderer.cgImage
        }
        return builds.counts.reduce(into: [:]) { counts, part in
            counts[part.key] = part.value - first[part.key, default: 0]
        }
    }

    /// Each part of the middle is built at an update once at most, whether the middle overflows or not, and exactly as
    /// often when it overflows as when it is drawn whole. The two are drawn again until they agree, since SwiftUI
    /// builds parts without need while it settles in a new process, and after each pass that work gets its turn
    /// (`DropdownRedrawTests.check`). The first pass never counts: before SwiftUI has settled the two can agree by
    /// chance. A middle built twice is built twice in every pass.
    @Test(arguments: Kind.allCases)
    func `a middle that overflows is built once, as one that fits is`(kind: Kind) {
        let limit: CGFloat = 480
        #expect(FrameCheck.size(of: kind.view(at: 0).environment(\.dropdownHeightLimit, limit)).height == limit)
        let updates = 30
        var (whole, overflowing) = ([DropdownBuilds.Part: Int](), [DropdownBuilds.Part: Int]())
        for pass in 1 ... DropdownRedrawTests.passes {
            whole = Self.builds(kind, limit: .infinity, updates: updates)
            overflowing = Self.builds(kind, limit: limit, updates: updates)
            if pass > 1, whole == overflowing {
                break
            }
            guard SpareTime.wait() else { return }
        }
        #expect(overflowing[.topUsers, default: 0] > 0, "the scrolling middle was not built at all")
        for part in DropdownBuilds.Part.allCases {
            let (once, scrolled) = (whole[part, default: 0], overflowing[part, default: 0])
            #expect(scrolled <= updates, "\(part.rawValue) was built \(scrolled) times in \(updates) updates")
            #expect(scrolled == once, "\(part.rawValue): \(scrolled) overflowing, \(once) whole")
        }
    }

    // MARK: Where it scrolls

    /// The footer and the header stay whole at any limit; the middle takes what is left.
    @Test(arguments: [400, 540, 628] as [CGFloat])
    func `the middle takes the room between the header and the footer`(limit: CGFloat) {
        let view = Kind.cpu.view(at: 0).environment(\.dropdownHeightLimit, limit)
        #expect(FrameCheck.size(of: view) == CGSize(width: 348, height: limit))
        let rects = FrameCheck.rects(of: view)
        expectRect(rects, "header", top: 0, height: 56)
        expectRect(rects, "middle", left: 0, top: 57, width: 348, height: limit - 57 - 45)
        expectRect(rects, "footer", left: 0, top: limit - 44, width: 348, height: 44)
    }

    /// Under the limit the scroll view is as tall as its content, to the point, and the limit adds nothing.
    @Test func `a middle that fits takes its own height`() {
        let view = MemoryDropdownView(DropdownSamples.memory, onBack: {}, onOpenSystem: {})
        let whole = FrameCheck.size(of: view.environment(\.dropdownHeightLimit, .infinity))
        #expect(whole == CGSize(width: 348, height: 563))
        for limit in [563, 600, 5000] as [CGFloat] {
            #expect(FrameCheck.size(of: view.environment(\.dropdownHeightLimit, limit)) == whole, "limit \(limit)")
        }
        #expect(FrameCheck.size(of: view.environment(\.dropdownHeightLimit, 562)).height == 562)
    }
}
