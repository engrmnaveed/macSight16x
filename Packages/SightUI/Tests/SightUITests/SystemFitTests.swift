// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The widest text each part of the overview can show fits the narrowest room it gets, so a number is never cut, as
/// `TileFitTests` does for Glance's tiles: a change of font, padding or wording that breaks this fails here instead of
/// showing an ellipsis.
///
/// The narrowest panel is a column of 260 (`SystemLayout.minimumColumnWidth`), 236 inside its padding. A header that
/// does not fit on one line puts its second line under the first; the test is that no part of either line, in the
/// worst case, runs past the padding. Figures in the table are measured against their columns.
@MainActor
struct SystemFitTests {
    private let now = SystemSamples.now
    private let formatter = FixedRendering.formatter

    /// The narrowest a panel is: a column of 260.
    private static let narrowest = SystemLayout.minimumColumnWidth

    private func width(_ view: some View) -> CGFloat {
        let renderer = HostedProcess.renderer(of: view.fixedSize().modifier(FixedRendering(scheme: .light)))
        renderer.scale = 1
        return CGFloat(renderer.cgImage?.width ?? .max)
    }

    /// A panel of an overview, alone, in a column of a width: what each part of its header was laid out at.
    private func header(
        _ kind: SystemPanelKind,
        _ overview: SystemOverview,
        column: CGFloat = SystemFitTests.narrowest
    ) throws -> [String: CGRect] {
        let model = try #require(SystemPanelModel.make(kind, in: overview, formatter: formatter))
        let view = SystemPanelView(model: model, range: .lastHour, window: overview.window, caption: nil, onOpen: nil)
            .frame(width: column)
        return WindowCheck.rects(of: view)
    }

    /// Every part of the header stays inside the padding on both sides, and the header is one line or two.
    private func expectFits(
        _ rects: [String: CGRect],
        _ kind: SystemPanelKind,
        column: CGFloat = SystemFitTests.narrowest,
        _ what: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        // The rectangles are in the panel's own coordinates, so the padding is on both sides of the room.
        let room = SystemLayout.panelPaddingAcross ... column - SystemLayout.panelPaddingAcross
        for part in ["label", "value", "detail"] {
            guard let rect = rects["panel.\(kind.rawValue).header.\(part)"] else { continue }
            #expect(
                rect.minX >= room.lowerBound - 0.5 && rect.maxX <= room.upperBound + 0.5,
                "\(what): \(part) is \(rect), room is \(room)",
                sourceLocation: sourceLocation
            )
        }
        if let header = rects["panel.\(kind.rawValue).header"] {
            #expect(
                header.height <= 2 * SystemLayout.headerHeight + 14,
                "\(what): the header is \(header.height) tall",
                sourceLocation: sourceLocation
            )
        }
    }

    // MARK: Network

    private func network(received: Double, sent: Double) -> SystemOverview {
        let calm = SystemSamples.overview()
        let panel = SystemNetworkPanel(
            received: SystemMetricLine(SystemSamples.recent(.bytesPerSecond, received)),
            sent: SystemMetricLine(SystemSamples.recent(.bytesPerSecond, sent))
        )
        return SystemOverview(
            now: now, range: .lastHour, cpu: nil, memory: nil, network: panel, disk: nil, battery: nil,
            topUsers: calm.topUsers
        )
    }

    /// The largest number of every unit on both rates: "999 bytes/s" to "9.2 EB/s".
    @Test(arguments: [0, 999, 999_000, 999_000_000, 999e9, 999e12, 999e15, 9.2e18] as [Double])
    func `the widest rates of every unit fit the narrowest panel`(bytesPerSecond: Double) throws {
        let rects = try header(.network, network(received: bytesPerSecond, sent: bytesPerSecond))
        expectFits(rects, .network, "\(bytesPerSecond) bytes a second")
    }

    /// The frame's sample reads on one line in the first window's columns (300).
    @Test func `the frame's network sample is one line in the first window`() throws {
        let overview = network(received: 4_200_000, sent: 310_000)
        let rects = try header(.network, overview, column: 300)
        #expect(rects["panel.network.header"]?.height == SystemLayout.headerHeight)
        expectFits(rects, .network, column: 300, "the sample")
    }

    // MARK: The others

    @Test func `the widest memory header fits the narrowest panel`() throws {
        let calm = try #require(SystemSamples.overview().memory)
        for (installed, pressure) in [
            (128, MemoryPressureState.elevated),
            (1536, .high),
            (8, .notReadYet),
            (96, .normal),
        ] {
            let panel = SystemMemoryPanel(
                usage: SystemMetricLine(SystemSamples.recent(.fraction, 1)),
                installed: .known(Int64(installed) * 1_073_741_824),
                pressure: pressure,
                users: nil
            )
            _ = calm
            let overview = SystemOverview(
                now: now, range: .lastHour, cpu: nil, memory: panel, network: nil, disk: nil, battery: nil,
                topUsers: nil
            )
            try expectFits(header(.memory, overview), .memory, "\(installed) GB, \(pressure)")
        }
    }

    @Test func `the widest disk header fits the narrowest panel`() throws {
        let calm = try #require(SystemSamples.overview().disk)
        for (free, total) in [(999e9, 999e12), (999e12, 999e12), (1e9, 2e9), (999e9, 999e9)] {
            let panel = SystemDiskPanel(
                free: SystemSamples.recent(.bytes, free),
                total: .known(Int64(total)),
                read: calm.read,
                write: calm.write,
                users: nil
            )
            let overview = SystemOverview(
                now: now, range: .lastHour, cpu: nil, memory: nil, network: nil, disk: panel, battery: nil,
                topUsers: nil
            )
            let rects = try header(.disk, overview)
            expectFits(rects, .disk, "\(free) free of \(total)")
            if let bar = rects["panel.disk.bar"] {
                #expect(bar.width >= SystemLayout.barMinimumWidth - 0.5, "the bar keeps its least width")
            }
        }
    }

    @Test func `the widest CPU and battery headers fit the narrowest panel`() throws {
        let cpu = SystemCPUPanel(
            usage: SystemMetricLine(SystemSamples.recent(.fraction, 1)),
            load: SystemSamples.recent(.load, 9999.99),
            users: nil
        )
        let battery = SystemBatteryPanel(
            charge: SystemMetricLine(SystemSamples.recent(.fraction, 1)),
            timeLine: .timeLeft(.known(23 * 3600 + 59 * 60)),
            users: nil
        )
        let overview = SystemOverview(
            now: now, range: .lastHour, cpu: cpu, memory: nil, network: nil, disk: nil, battery: battery, topUsers: nil
        )
        try expectFits(header(.cpu, overview), .cpu, "CPU at 100%, load 9,999.99")
        try expectFits(header(.battery, overview), .battery, "battery at 100%")
    }

    /// The hottest a sensor and the fastest a fan can be written, in either unit. The frame's sample takes one line in
    /// the first window's columns, so its chart lines up with its neighbors'.
    @Test func `the widest Sensors header fits the narrowest panel, and the sample is one line`() throws {
        let hot = SystemSensorsPanel(
            hottest: SystemMetricLine(SystemSamples.recent(.celsius, 150)),
            ssd: SystemSamples.recent(.celsius, 150),
            battery: SystemSamples.recent(.celsius, 150),
            otherSensors: SystemSamples.recent(.celsius, 150),
            fans: SystemSamples.fans(10000, 10000),
            power: nil
        )
        try expectFits(header(.sensors, SystemSamples.overview(sensors: hot)), .sensors, "150 °C and 10,000 rpm")
        let sample = try header(.sensors, SystemSamples.overview(), column: 300)
        expectFits(sample, .sensors, column: 300, "the sample")
        #expect(sample["panel.sensors.header"]?.height == SystemLayout.headerHeight, "\(sample)")
    }

    /// The Sensors panel's rows, all of them, at the widest figure each can have: the source believes no more than
    /// 300 W of a processor and 100 W of the other two.
    @Test func `the widest Sensors rows fit the narrowest panel`() throws {
        let power = SystemPartPower(
            averagedOver: 30,
            atMost: 30,
            processor: SystemSamples.recent(.watts, 300),
            memory: SystemSamples.recent(.watts, 99.9),
            neuralEngine: SystemSamples.recent(.watts, 99.9)
        )
        let overview = SystemSamples.overview(
            sensors: SystemSamples.sensors(fans: SystemSamples.fans(10000, 10000), power: power)
        )
        let model = try #require(SystemPanelModel.make(.sensors, in: overview, formatter: formatter))
        let view = SystemPanelView(model: model, range: .lastHour, window: overview.window, caption: nil, onOpen: nil)
            .environment(\.sightDepth, .detail)
            .frame(width: Self.narrowest)
        let rects = WindowCheck.rects(of: view)
        guard case let .rows(rows) = model.readings else {
            Issue.record("the panel has no rows")
            return
        }
        #expect(rows.count == 8)
        for row in rows {
            let name = try #require(rects["panel.sensors.reading.\(row.id).name"])
            let words = width(Text(verbatim: row.name).sightType(.body))
            #expect(name.width >= words - 0.5, "\(row.name) needs \(words) and has \(name.width)")
            let figure = try #require(rects["panel.sensors.reading.\(row.id).figure"])
            #expect(figure.maxX <= Self.narrowest - SystemLayout.panelPaddingAcross + 0.5, "\(row.name)")
        }
    }

    /// The words that stand where a value would, in each state, fit the narrowest panel.
    @Test func `the words in a value's place fit the narrowest panel`() throws {
        for state in [SystemSamples.loading, SystemSamples.unavailable, SystemSamples.collecting] {
            for kind in state.panels {
                try expectFits(header(kind, state), kind, "\(kind) in a state")
            }
        }
    }

    // MARK: The table's figures

    private func figure(_ readout: VitalReadout) -> CGFloat {
        width(ReadoutText(readout: readout, style: .data))
    }

    /// A figure's column in the table.
    private func column(_ figure: SystemFigure) -> CGFloat {
        switch figure {
        case .cpu: SystemLayout.cpuColumn
        case .memory: SystemLayout.memoryColumn
        case .power: SystemLayout.powerColumn
        case .diskRate: .infinity
        }
    }

    @Test func `the widest figures fit their columns`() {
        let petabyte = 1_125_899_906_842_624.0
        let worst: [SystemFigure: [Double]] = [
            .cpu: [1, 0.999, 0.004, 0],
            .memory: [999 * petabyte, 1_073_741_824 * 999, 999.0 * 1_048_576],
            .power: [999.9, 0.04, 0, 99.9],
        ]
        for (kind, values) in worst {
            for value in values {
                let readout = kind.readout(.known(value), formatter: formatter)
                #expect(figure(readout) <= column(kind), "\(kind) \(value): \(figure(readout)) in \(column(kind))")
            }
        }
        for kind in [SystemFigure.cpu, .memory, .power] {
            for unknown in [Observed<Double>.unknown(.notReported), .unknown(.notCovered), .known(-1)] {
                let readout = kind.readout(unknown, formatter: formatter)
                #expect(figure(readout) <= column(kind), "\(kind) \(unknown): \(figure(readout)) in \(column(kind))")
            }
        }
    }

    /// A process count of any plausible size and the widest pid fit the Processes column.
    @Test func `a count and a pid fit the processes column`() {
        let count = width(Text(verbatim: formatter.count(999_999)).sightType(.data))
        #expect(count <= SystemLayout.processesColumn)
        let pid = width(Text(verbatim: SystemText.pid("99999")).sightType(.dataSmall))
        #expect(pid <= SystemLayout.processesColumn, "\(pid)")
    }

    /// Every column's header word fits its column.
    @Test func `the column headers fit their columns`() {
        let columns: [(String, CGFloat)] = [
            (SystemText.processesColumn, SystemLayout.processesColumn), (SystemText.cpuColumn, SystemLayout.cpuColumn),
            (SystemText.memoryColumn, SystemLayout.memoryColumn), (SystemText.power, SystemLayout.powerColumn),
        ]
        for (text, column) in columns {
            #expect(width(Text(verbatim: text).sightType(.caption)) <= column, "\(text)")
        }
    }

    /// In the narrowest table (a table that spans two columns of 260) the name still has room for a short name.
    @Test func `the narrowest table leaves its names room`() {
        let table = 2 * Self.narrowest + SystemLayout.gridGap - 2 * SystemLayout.panelPaddingAcross
        let fixed = SystemLayout.glyphSize + SystemLayout.processesColumn + SystemLayout.cpuColumn
            + SystemLayout.memoryColumn + SystemLayout.powerColumn + SystemLayout.chevronColumn
        let gaps = 6 * SystemLayout.columnGap
        #expect(table - fixed - gaps >= 96, "the name column is \(table - fixed - gaps)")
    }
}

// MARK: - The words beside a power

extension SystemFitTests {
    /// A power's words change five times in the first half minute, "over 5 seconds" to "over 30 seconds". Every part of
    /// every row is where it ends up from the start, with no value yet as well, and none of the words is wider than the
    /// room kept for them.
    @Test func `nothing in a power's row moves as its words change`() throws {
        let waiting = VitalMetric(unit: .watts, availability: .notAnsweredYet, series: .empty)
        let none = SystemPartPower(
            averagedOver: 5, atMost: 30, processor: waiting, memory: waiting, neuralEngine: waiting
        )
        let last = try powerRow(SystemSamples.partPower(over: 30))
        let room = try #require(last["caption"])
        for seconds in stride(from: 5.0, through: 25, by: 5) {
            let words = SystemText.over(formatter.duration(.seconds(seconds)))
            #expect(width(Text(verbatim: words).sightType(.caption)) <= room.width + 0.5, "\(words)")
            #expect(try powerRow(SystemSamples.partPower(over: seconds)) == last, "\(words)")
        }
        let first = try powerRow(none)
        #expect(first["name"]?.minX == last["name"]?.minX)
        #expect(first["caption"]?.width == room.width)
    }

    /// Where the parts of the processor's row are, from the narrowest panel's top left corner.
    private func powerRow(_ power: SystemPartPower) throws -> [String: CGRect] {
        let overview = SystemSamples.overview(sensors: SystemSamples.sensors(power: power))
        let model = try #require(SystemPanelModel.make(.sensors, in: overview, formatter: formatter))
        let view = SystemPanelView(model: model, range: .lastHour, window: overview.window, caption: nil, onOpen: nil)
            .environment(\.sightDepth, .detail)
            .frame(width: Self.narrowest)
        let rects = WindowCheck.rects(of: view)
        var parts: [String: CGRect] = [:]
        for part in ["name", "caption", "figure"] {
            let rect = try #require(rects["panel.sensors.reading.power.processor.\(part)"], "\(part)")
            parts[part] = rect
        }
        return parts
    }
}
