// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The widest text each part of the CPU detail can show fits the room it gets, and the cores always fit their card, so
/// a number is never cut, as `SystemFitTests` does for the overview: a change of font, padding or wording that breaks
/// this fails here instead of showing an ellipsis or a bar past the card.
@MainActor
struct CPUDetailFitTests {
    private let now = CPUDetailSamples.now
    private let calm = CPUDetailSamples.detail()

    private static let smallest = CPUDetailPreviewContent.minimum

    private func rects(
        _ detail: CPUDetail,
        depth: Depth = .glance,
        size: CGSize = CPUDetailFitTests.smallest
    ) -> [String: CGRect] {
        WindowCheck.rects(of: CPUDetailPreviewContent.content(detail, depth: depth, size: size))
    }

    private func part(_ rects: [String: CGRect], _ name: String) throws -> CGRect {
        try #require(rects[name], "\(name) was not drawn")
    }

    /// A detail like the calm one with other parts.
    private func detail(
        now: Date? = nil,
        range: ChartRange = .lastHour,
        usage: SystemMetricLine? = nil,
        cores: [VitalMetric]? = nil,
        loads: [VitalMetric]? = nil,
        coreCount: Observed<Int>? = nil
    ) -> CPUDetail {
        CPUDetail(
            now: now ?? self.now,
            range: range,
            usage: usage ?? calm.usage,
            user: calm.user,
            system: calm.system,
            cores: cores ?? calm.cores,
            loadAverages: loads ?? calm.loadAverages,
            coreCount: coreCount ?? calm.coreCount,
            bootTime: calm.bootTime,
            topUsers: calm.topUsers
        )
    }

    // MARK: The big number

    /// "100%" in `stat-xl`, then "of 1,000 cores", stay inside the block, whose first row is 256 wide.
    @Test func `the widest big number and its second line stay inside the block`() throws {
        let full = SystemMetricLine(SystemSamples.recent(.fraction, 1))
        let rects = rects(detail(usage: full, coreCount: .known(1000)))
        let now = try part(rects, "now")
        let value = try part(rects, "now.value")
        let cores = try part(rects, "now.cores")
        #expect(value.minX >= now.minX - 0.5)
        #expect(cores.maxX <= now.maxX + 0.5, "'of 1,000 cores' ends at \(cores.maxX), the block at \(now.maxX)")
        #expect(cores.minX >= value.maxX + 8 - 0.5)
    }

    /// A load average of three digits needs more than the 256: the block grows by what it needs and the cores card
    /// gives way, with nothing cut and nothing overlapping.
    @Test func `a load average of three digits widens the block and nothing overlaps`() throws {
        let loads = [312.45, 298.10, 250.00].map { SystemSamples.recent(.load, $0) }
        let rects = rects(detail(loads: loads))
        let now = try part(rects, "now")
        let load = try part(rects, "now.load")
        let cores = try part(rects, "cores")
        #expect(now.width > 256, "the block is wider than the frame's 256 for a figure that needs it")
        #expect(load.maxX <= now.maxX + 0.5, "the load ends at \(load.maxX), the block at \(now.maxX)")
        #expect(abs(cores.minX - now.maxX - 12) <= 0.5, "the cores card is 12 after the block")
        #expect(cores.maxX <= 24 + 704 + 0.5)
    }

    @Test func `the usual figures leave the block at the frame's 256`() throws {
        let now = try part(rects(calm), "now")
        #expect(abs(now.width - 256) <= 0.5)
    }

    // MARK: The chart's header and labels

    /// The longest header the smallest window can have: the 30-day title, both keys and a peak with a date, in a card
    /// 704 wide. The peak ends at the card's padding and stays clear of the keys.
    @Test func `the title, the keys and the longest peak fit the smallest card`() throws {
        // 12:59 PM, Nov 13: 18 days, 21 hours and 3 minutes before 10:02 AM, Dec 2.
        let ago = 18 * 86400 + 21 * 3600 + 3 * 60
        func line(_ high: Double) -> SystemMetricLine {
            SystemMetricLine(VitalMetric(
                unit: .fraction,
                availability: .available,
                series: VitalSeries(readInterval: nil, points: [
                    VitalPoint(time: now.addingTimeInterval(-Double(ago)), reading: .known(high)),
                    VitalPoint(time: now, reading: .known(high * 0.2)),
                ])
            ))
        }
        let rects = rects(CPUDetail(
            now: now, range: .last30Days, usage: line(1), user: line(0.6), system: line(0.4),
            cores: calm.cores, loadAverages: calm.loadAverages, coreCount: calm.coreCount,
            bootTime: calm.bootTime, topUsers: nil
        ))
        let card = try part(rects, "history")
        let system = try part(rects, "history.key.1")
        let peak = try part(rects, "history.peak")
        #expect(peak.maxX <= card.maxX - 16 + 0.5, "the peak ends at \(peak.maxX), the padding at \(card.maxX - 16)")
        #expect(peak.minX >= system.maxX + 12 - 0.5, "the peak starts at \(peak.minX), the keys end at \(system.maxX)")
    }

    /// Five labels never run into each other or out of the chart, at the smallest window, for each range, with the
    /// year shown (a date not in this year) and with 12-hour clock times.
    @Test(arguments: ChartRange.allCases)
    func `the time labels do not overlap and stay inside the chart`(range: ChartRange) throws {
        // Early January: the first labels of a month are in the year before and carry it.
        let january = now.addingTimeInterval(39 * 86400)
        if range == .last30Days {
            let first = range.axisLabels(endingAt: january, formatter: FixedRendering.formatter).first
            #expect(first?.text.contains("2026") == true, "the first label is in last year and says so")
        }
        let rects = rects(detail(now: january, range: range))
        let chart = try part(rects, "history.chart")
        let labels = try (0 ..< 5).map { try part(rects, "history.time.\($0)") }
        #expect(labels[0].minX >= chart.minX - 0.5)
        #expect(labels[4].maxX <= chart.maxX + 0.5)
        for (before, after) in zip(labels, labels.dropFirst()) {
            #expect(before.maxX + 4 <= after.minX, "\(range): \(before) and \(after) are too close")
        }
    }

    // MARK: The cores

    /// How wide a number under a bar is, at `micro`.
    private func width(of text: String) -> CGFloat {
        let view = Text(verbatim: text).sightType(.micro).fixedSize().modifier(FixedRendering(scheme: .light))
        let renderer = HostedProcess.renderer(of: view)
        renderer.scale = 1
        return CGFloat(renderer.cgImage?.width ?? .max)
    }

    /// A number shown under a bar is two digits at the widest for the cores a Mac has, and fits the least pitch at
    /// which
    /// numbers are shown: it never runs into the next.
    @Test func `a core's number fits the least pitch at which numbers are shown`() {
        #expect(width(of: "88") <= CPUDetailLayout.minimumLabelPitch)
        #expect(width(of: "88") > 0)
    }

    /// The bars and gaps always fit their room: the frame's 20 and 8 while they do, then in proportion.
    nonisolated static let counts = [1, 2, 8, 12, 14, 24, 32, 64, 100, 128]
    nonisolated static let rooms: [Double] = [404, 624, 200, 50]
    nonisolated static let impossibleRooms: [Double] = [0, -5, .infinity, .nan]

    @Test(arguments: counts, rooms)
    func `the bars fit their room at every count`(count: Int, room: Double) {
        let bars = CPUDetailLayout.coreBars(count: count, room: room)
        let used = Double(count) * bars.width + Double(count - 1) * bars.gap
        #expect(used <= room + 0.001, "\(count) bars of \(bars.width) and gaps of \(bars.gap) use \(used) of \(room)")
        #expect(bars.width > 0 && bars.width <= 20)
        #expect(bars.gap > 0 && bars.gap <= 8)
        #expect(bars.showsNumbers == (bars.width + bars.gap >= 14))
        if Double(count) * 20 + Double(count - 1) * 8 <= room {
            #expect(bars.width == 20 && bars.gap == 8, "while they fit, the frame's own")
        } else {
            #expect(abs(bars.width / bars.gap - 20.0 / 8.0) < 1e-9, "past that, in the frame's proportion")
            #expect(abs(used - room) < 0.001, "and they fill the room")
        }
    }

    @Test(arguments: [0, -1], rooms + impossibleRooms)
    func `no cores, or no room, give the frame's sizes and no trap`(count: Int, room: Double) {
        let bars = CPUDetailLayout.coreBars(count: count, room: room)
        #expect(bars.width == 20 && bars.gap == 8 && bars.showsNumbers)
    }

    @Test(arguments: [1, 12], impossibleRooms)
    func `a room that is not a size gives the frame's sizes`(count: Int, room: Double) {
        let bars = CPUDetailLayout.coreBars(count: count, room: room)
        #expect(bars.width == 20 && bars.gap == 8 && bars.showsNumbers)
    }

    /// 12 cores stand at the frame's sizes in the smallest card, which is 436 wide: 328 of its 404.
    @Test func `the frame's twelve cores keep their sizes in the smallest window`() {
        let bars = CPUDetailLayout.coreBars(count: 12, room: 436 - 32)
        #expect(bars.width == 20 && bars.gap == 8 && bars.showsNumbers)
    }

    /// Thirty-two cores at the smallest window shrink, keep their numbers where there is pitch for them, and stay in
    /// the card.
    @Test func `thirty-two cores at the smallest window still have their numbers`() {
        let bars = CPUDetailLayout.coreBars(count: 32, room: 436 - 32)
        #expect(bars.width < 20)
        #expect(bars.showsNumbers == (bars.width + bars.gap >= 14))
        #expect(bars.width + bars.gap > 12, "the pitch is \(bars.width + bars.gap)")
    }

    /// With more cores than a number can stand under, the numbers are left out and the bars remain.
    @Test func `with a very narrow pitch the numbers are left out`() throws {
        let rects = rects(detail(cores: (0 ..< 128).map { _ in CPUDetailSamples.core(0.5) }))
        #expect(rects["cores.bar.127"] != nil)
        #expect(rects["cores.number.127"] == nil)
        #expect(rects["cores.number.0"] == nil)
        let area = try part(rects, "cores.area")
        #expect(try part(rects, "cores.bar.127").maxX <= area.maxX + 0.5)
    }
}
