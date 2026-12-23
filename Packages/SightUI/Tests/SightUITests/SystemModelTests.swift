// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// What the overview takes and what it makes of it: which panels are drawn, how lists are ranked and capped, how a
/// panel's states are told apart, and the words each panel's header and second line say (B16, F7; copy guide §5, §7).
struct SystemModelTests {
    private let formatter = FixedRendering.formatter
    private let now = SystemSamples.now

    private func panels(_ overview: SystemOverview) -> [SystemPanelModel] {
        SystemPanelModel.all(in: overview, formatter: formatter)
    }

    private func panel(_ kind: SystemPanelKind, _ overview: SystemOverview) throws -> SystemPanelModel {
        try #require(SystemPanelModel.make(kind, in: overview, formatter: formatter))
    }

    // MARK: Which panels are drawn

    @Test func `the calm overview draws seven panels in the frames' order`() {
        let all: [SystemPanelKind] = [.cpu, .memory, .network, .disk, .battery, .sensors, .gpu]
        #expect(SystemSamples.overview().panels == all)
        #expect(panels(SystemSamples.overview()).map(\.id) == all)
    }

    /// A source not in the provider's list has no panel; the overview says `nil` for it.
    @Test func `a panel that is not given is not drawn`() {
        #expect(SystemSamples.veryLittle.panels == [.cpu, .memory, .network, .disk])
    }

    /// Hardware that is not on this Mac gives no panel, even when the feed passes its source along.
    @Test func `a source that says it is not on this Mac has no panel`() {
        let calm = SystemSamples.overview()
        let absent = VitalMetric(unit: .fraction, availability: .unavailable(.notOnThisMac), series: .empty)
        let overview = SystemOverview(
            now: now,
            range: .lastHour,
            cpu: calm.cpu,
            memory: calm.memory,
            network: calm.network,
            disk: calm.disk,
            battery: SystemBatteryPanel(charge: SystemMetricLine(absent), timeLine: .none, users: nil),
            topUsers: calm.topUsers
        )
        #expect(overview.panels == [.cpu, .memory, .network, .disk])
    }

    /// Unavailable for any other cause, the panel stays and says so.
    @Test(arguments: [VitalUnavailableReason.needsMoreAccess, .notSupportedBySystem])
    func `a source unavailable for another cause keeps its panel`(reason: VitalUnavailableReason) throws {
        let battery = SystemBatteryPanel(
            charge: SystemMetricLine(VitalMetric(unit: .fraction, availability: .unavailable(reason), series: .empty)),
            timeLine: .none,
            users: nil
        )
        let calm = SystemSamples.overview()
        let overview = SystemOverview(
            now: now, range: .lastHour, cpu: calm.cpu, memory: calm.memory, network: calm.network,
            disk: calm.disk, battery: battery, topUsers: nil
        )
        #expect(overview.panels.contains(.battery))
        let model = try panel(.battery, overview)
        #expect(model.state == .unavailable(reason))
        #expect(model.value?.shown == .word("Unavailable"))
        #expect(model.unavailableNote == VitalsText.unavailableHelp(reason))
        #expect(model.help == VitalsText.unavailableHelp(reason))
    }

    @Test func `a source that gives no cause says only that it is not available`() throws {
        let battery = SystemBatteryPanel(
            charge: SystemMetricLine(VitalMetric(unit: .fraction, availability: .unavailable(nil), series: .empty)),
            timeLine: .none,
            users: nil
        )
        let overview = SystemOverview(
            now: now, range: .lastHour, cpu: nil, memory: nil, network: nil, disk: nil, battery: battery,
            topUsers: nil
        )
        let model = try panel(.battery, overview)
        #expect(model.unavailableNote == "Not available.")
        #expect(model.help == nil)
    }

    // MARK: The states of a panel

    @Test func `the sources that have not answered make skeletons, never zeros`() {
        let loading = panels(SystemSamples.loading)
        #expect(loading.count == 7)
        for model in loading {
            #expect(model.state == .loading, "\(model.label)")
            if case .sentence = model.users {
                continue
            }
            if let users = model.users {
                guard case .notRead = users else {
                    Issue.record("\(model.label) lists apps while loading")
                    continue
                }
            }
        }
    }

    @Test func `a panel with a value is normal and the unavailable one is the only one that is not`() {
        let states = panels(SystemSamples.unavailable).map(\.state)
        #expect(states == [.normal, .normal, .normal, .normal, .unavailable(.notSupportedBySystem), .normal])
    }

    /// One line of a two-line chart that has not answered keeps the panel normal: only the key and the line say so.
    @Test func `one of two lines not answered yet leaves the panel normal`() throws {
        let calm = try #require(SystemSamples.overview().disk)
        let disk = SystemDiskPanel(
            free: calm.free,
            total: calm.total,
            read: calm.read,
            write: .notAnswered(.bytesPerSecond),
            users: calm.users
        )
        let overview = SystemOverview(
            now: now, range: .lastHour, cpu: nil, memory: nil, network: nil, disk: disk, battery: nil, topUsers: nil
        )
        let model = try panel(.disk, overview)
        #expect(model.state == .normal)
        #expect(model.keys.map(\.state) == [.available, .notReadYet])
        #expect(model.keys.map(\.label) == ["Read 18 MB/s", "Write"])
    }

    // MARK: Headers: the words

    @Test func `CPU reads its usage, then the load average`() throws {
        let model = try panel(.cpu, SystemSamples.overview())
        #expect(model.value?.shown == .text("23%"))
        #expect(model.detail == "load 2.41")
        #expect(model.headerSpoken == SpokenElement(label: "CPU", value: "23%, load 2.41"))
        #expect(model.opensDetail)
    }

    @Test func `no other panel opens a detail page`() {
        #expect(panels(SystemSamples.overview()).filter(\.opensDetail).map(\.id) == [.cpu])
    }

    @Test(arguments: [
        (MemoryPressureState.normal, "of 24 GB · pressure normal", "of 24 gigabytes, pressure normal"),
        (.elevated, "of 24 GB · pressure elevated", "of 24 gigabytes, pressure elevated"),
        (.high, "of 24 GB · pressure high", "of 24 gigabytes, pressure high"),
        // Not reported yet is the usual state for most of a session: read, but not drawn.
        (.notReadYet, "of 24 GB", "of 24 gigabytes, pressure not reported yet"),
        (.unavailable(nil), "of 24 GB", "of 24 gigabytes"),
        (.noReading, "of 24 GB", "of 24 gigabytes"),
    ])
    func `memory reads its installed size and its pressure`(
        pressure: MemoryPressureState,
        shown: String,
        spoken: String
    ) throws {
        let calm = try #require(SystemSamples.overview().memory)
        let memory = SystemMemoryPanel(usage: calm.usage, installed: calm.installed, pressure: pressure, users: nil)
        let overview = SystemOverview(
            now: now, range: .lastHour, cpu: nil, memory: memory, network: nil, disk: nil, battery: nil,
            topUsers: nil
        )
        let model = try panel(.memory, overview)
        #expect(model.detail == shown)
        #expect(model.headerSpoken == SpokenElement(label: "Memory", value: "61%, " + spoken))
    }

    @Test func `memory leaves out an installed size it does not know`() throws {
        let calm = try #require(SystemSamples.overview().memory)
        for installed in [Observed<Int64>.unknown(.notReported), .known(0), .known(-5)] {
            let memory = SystemMemoryPanel(usage: calm.usage, installed: installed, pressure: .normal, users: nil)
            let overview = SystemOverview(
                now: now, range: .lastHour, cpu: nil, memory: memory, network: nil, disk: nil, battery: nil,
                topUsers: nil
            )
            let model = try panel(.memory, overview)
            #expect(model.detail == "pressure normal", "\(installed)")
        }
    }

    @Test func `network reads received and sent, each with its unit`() throws {
        let model = try panel(.network, SystemSamples.overview())
        let rates = try #require(model.rates)
        #expect(try rates.received.shown == .quantity(#require(formatter.byteRateQuantity(bytesPerSecond: 4_200_000))))
        #expect(rates.sent.spoken == "310 kilobytes per second")
        #expect(model.headerSpoken == SpokenElement(
            label: "Network",
            value: "Received, 4.2 megabytes per second. Sent, 310 kilobytes per second."
        ))
        #expect(model.keys.map(\.label) == ["Received", "Sent"])
        guard case let .sentence(words) = model.users else {
            Issue.record("the network panel lists no apps")
            return
        }
        #expect(words == "Sight can't see yet how much each app sends or receives.")
    }

    @Test func `disk reads its free space, its size and a bar of the used part`() throws {
        let model = try panel(.disk, SystemSamples.overview())
        #expect(try model.value?.shown == .quantity(#require(formatter.byteSizeQuantity(412_000_000_000))))
        #expect(model.detail == "free of 994 GB")
        let bar = try #require(model.bar)
        #expect(abs(bar.used - 582.0 / 994) < 1e-9)
        #expect(bar.spoken == SpokenElement(label: "Disk", value: "582 gigabytes used of 994 gigabytes"))
        #expect(model.headerSpoken == SpokenElement(
            label: "Disk",
            value: "412 gigabytes free of 994 gigabytes, 582 gigabytes used of 994 gigabytes"
        ))
        #expect(model.keys.map(\.label) == ["Read 18 MB/s", "Write 6.0 MB/s"])
    }

    /// Free space above the volume's size cannot be right: there is no bar, and nothing is claimed about used space.
    @Test func `disk draws no bar for a size that cannot be right or is not known`() throws {
        let calm = try #require(SystemSamples.overview().disk)
        for total in [Observed<Int64>.known(100_000_000_000), .known(0), .unknown(.notReported)] {
            let disk = SystemDiskPanel(free: calm.free, total: total, read: calm.read, write: calm.write, users: nil)
            let overview = SystemOverview(
                now: now, range: .lastHour, cpu: nil, memory: nil, network: nil, disk: disk, battery: nil,
                topUsers: nil
            )
            let model = try panel(.disk, overview)
            #expect(model.bar == nil, "\(total)")
            #expect(model.detail == "free", "\(total)")
        }
    }

    static let batteryLines: [(SystemBatteryLine, String?)] = [
        (.timeLeft(.known(5 * 3600 + 12 * 60)), "5 h 12 min left"),
        (.timeLeft(.known(59.9 * 60)), "59 min left"),
        (.untilFull(.known(42 * 60)), "42 min until full"),
        (.timeLeft(.unknown(.notReported)), nil),
        (.untilFull(.unknown(.notReported)), nil),
        (.timeLeft(.known(-1)), nil),
        (.timeLeft(.known(.nan)), nil),
        (.none, nil),
    ]

    @Test(arguments: batteryLines)
    func `battery reads the time left, or until full, or nothing`(line: SystemBatteryLine, shown: String?) throws {
        let calm = try #require(SystemSamples.overview().battery)
        let battery = SystemBatteryPanel(charge: calm.charge, timeLine: line, users: nil)
        let overview = SystemOverview(
            now: now, range: .lastHour, cpu: nil, memory: nil, network: nil, disk: nil, battery: battery,
            topUsers: nil
        )
        let model = try panel(.battery, overview)
        #expect(model.detail == shown)
        #expect(model.headerSpoken.value == (shown.map { "78%, " + $0 } ?? "78%"))
    }

    /// Power draw is left out, since it is for the battery's detail (docs/engineering/views.md §6.9), and "energy
    /// impact" is never used (decision #58).
    @Test func `the battery says nothing of power draw`() throws {
        let model = try panel(.battery, SystemSamples.overview())
        #expect(model.detail == "5 h 12 min left")
        guard case let .rows(_, caption) = model.users else {
            Issue.record("the battery lists the apps that use the most power")
            return
        }
        #expect(caption == "Power")
    }

    // MARK: Whole overview

    @Test func `an overview keeps its rules through coding`() throws {
        for overview in [SystemSamples.overview(.last7Days), SystemSamples.unavailable, SystemSamples.offline] {
            let data = try JSONEncoder().encode(overview)
            let again = try JSONDecoder().decode(SystemOverview.self, from: data)
            #expect(again == overview)
        }
    }
}
