// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// The disk dropdown's inputs (A7d): the samples and their coding, the order of the volumes, and the figures of a
/// volume with its line and its bar. The header and the rates are in `DiskDropdownHeaderTests`, the top users' list
/// in `ProcessListTests`, what VoiceOver reads in `DiskDropdownSpokenTests`.
@MainActor
struct DiskDropdownModelTests {
    private let formatter = VitalsFixture.formatter
    private typealias Fixture = DiskDropdownFixture

    private func names(_ model: DiskDropdown) -> [String] {
        Fixture.volumes(of: model).map(\.shownName)
    }

    private func space(_ volume: DiskDropdown.Volume) -> DiskVolumeSpace {
        volume.space(window: Fixture.window, formatter: formatter)
    }

    // MARK: Coding

    @Test func `the samples survive coding unchanged`() throws {
        for model in [DiskDropdownSamples.disk, DiskDropdownSamples.diskStates] {
            let decoded = try JSONDecoder().decode(DiskDropdown.self, from: JSONEncoder().encode(model))
            #expect(decoded == model)
        }
    }

    @Test func `the chart shows the hour before now`() {
        #expect(DiskDropdownSamples.disk.window.end == DiskDropdownSamples.now)
        #expect(DiskDropdownSamples.disk.window.duration == 3600)
    }

    /// Decoding goes through the initializer: the volumes come out in the order they are shown, and a list that is not
    /// of disk reads is not one.
    @Test func `decoding keeps the initializer's rules`() throws {
        var object = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(DiskDropdownSamples.disk)) as? [String: Any]
        )
        let volumes = try #require((object["volumes"] as? [String: Any])?["known"] as? [Any])
        object["volumes"] = ["known": Array(volumes.reversed())]
        let cpuList = ProcessList(
            measure: .cpu,
            rows: [],
            scope: .yourProcesses,
            notReadable: 0,
            unranked: 0,
            notInList: nil
        )
        object["topUsers"] = try ["known": JSONSerialization.jsonObject(with: JSONEncoder().encode(cpuList))]
        let data = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(DiskDropdown.self, from: data)
        #expect(names(decoded) == ["Macintosh HD", "Backup"], "the startup volume first, as the initializer puts it")
        #expect(decoded.topUsers == .unknown(.notCovered), "a list of CPU is not a list of disk")
    }

    // MARK: Order

    /// The startup volume first, then the others by their shown name, whatever the order they were given in.
    @Test func `the startup volume comes first and the others by shown name`() {
        let volumes = [
            Fixture.volume("Zeta", instance: "1"),
            Fixture.volume("Backup", instance: "2", isInternal: false),
            Fixture.volume("Macintosh HD", instance: "3", startup: true),
            Fixture.volume("alpha", instance: "4"),
            Fixture.volume(nil, instance: "5"),
        ]
        let expected = ["Macintosh HD", "alpha", "Backup", "No readable name", "Zeta"]
        #expect(names(Fixture.dropdown(volumes)) == expected)
        #expect(names(Fixture.dropdown(volumes.reversed())) == expected)
        #expect(Fixture.dropdown(volumes) == Fixture.dropdown(volumes.reversed()))
    }

    /// The startup volume is first even when its name would come last.
    @Test func `a startup volume named last is still first`() {
        let model = Fixture.dropdown([
            Fixture.volume("Archive", instance: "1"),
            Fixture.volume("Zzz", instance: "2", startup: true),
        ])
        #expect(names(model) == ["Zzz", "Archive"])
    }

    /// Two volumes with one name keep one order: the volume's own instance settles it, never the order given.
    @Test func `volumes with equal names keep a fixed order`() {
        let volumes = [
            Fixture.volume("Backup", instance: "B-2", free: 1e9),
            Fixture.volume("Backup", instance: "B-3", free: 2e9),
            Fixture.volume("Backup", instance: "B-1", free: 3e9),
        ]
        let model = Fixture.dropdown(volumes)
        #expect(Fixture.volumes(of: model).map(\.instance.untrusted) == ["B-1", "B-2", "B-3"])
        #expect(Fixture.dropdown(volumes.reversed()) == model)
        #expect(Fixture.dropdown([volumes[1], volumes[2], volumes[0]]) == model)
    }

    /// Two names that differ only in case, and in numbers, sort as a person reads them.
    @Test func `names sort without regard to case and by the value of numbers`() {
        let model = Fixture.dropdown([
            Fixture.volume("Disk 10", instance: "1"),
            Fixture.volume("disk 2", instance: "2"),
            Fixture.volume("Disk 1", instance: "3"),
        ])
        #expect(names(model) == ["Disk 1", "disk 2", "Disk 10"])
    }

    /// A name with nothing readable left is shown as "No readable name", so it is ordered as that.
    @Test func `a name with nothing readable sorts as the words that stand for it`() {
        let model = Fixture.dropdown([
            Fixture.volume("\u{200B}\u{0007}", instance: "1"),
            Fixture.volume("Zeta", instance: "2"),
            Fixture.volume("Mac", instance: "3"),
            Fixture.volume(nil, instance: "4"),
        ])
        #expect(names(model) == ["Mac", "No readable name", "No readable name", "Zeta"])
    }

    /// A volume that does not say whether it is the startup volume is not taken for it.
    @Test func `a volume that may be the startup volume is not first`() {
        let unknown = DiskDropdown.Volume(
            instance: ObservedString("1"),
            name: .known(ObservedString("Aardvark")),
            isStartup: .unknown(.notReported),
            isInternal: .known(true),
            available: Fixture.size(1e9),
            total: .known(2_000_000_000)
        )
        let model = Fixture.dropdown([unknown, Fixture.volume("Zeta", instance: "2", startup: true)])
        #expect(names(model) == ["Zeta", "Aardvark"])
    }

    // MARK: A volume's figures and bar

    struct BarCase: Sendable {
        let free: Double
        let total: Int64
        let line: String
        let used: Double
    }

    /// The bar is the share of the volume that is used, worked out from the free figure the line shows, and the line
    /// is the copy guide's: "412 GB free of 994 GB".
    @Test(arguments: [
        BarCase(free: 412e9, total: 994_000_000_000, line: "412 GB free of 994 GB", used: 582.0 / 994.0),
        BarCase(free: 1.2e12, total: 2_000_000_000_000, line: "1.2 TB free of 2.0 TB", used: 0.4),
        BarCase(free: 0, total: 500_000_000_000, line: "0 bytes free of 500 GB", used: 1),
        BarCase(free: 500e9, total: 500_000_000_000, line: "500 GB free of 500 GB", used: 0),
        // The line rounds, the bar does not.
        BarCase(free: 412_499_999_999, total: 994_000_000_000, line: "412 GB free of 994 GB", used: 0.585010060363),
        BarCase(free: 999.4e9, total: 1_000_000_000_000, line: "999 GB free of 1.0 TB", used: 0.0006),
    ])
    func `a volume's bar is its used share and its line is the figures`(_ value: BarCase) throws {
        let space = space(Fixture.volume("Disk", instance: "1", free: value.free, total: .known(value.total)))
        #expect(space.line?.shown == value.line)
        let share = try #require(space.usedShare)
        #expect(abs(share - value.used) < 1e-9, "the used share is \(share), expected \(value.used)")
        #expect(space.state == nil)
    }

    @Test func `the line is read in words`() {
        #expect(space(Fixture.volume("Disk", instance: "1")).line?.spoken == "412 gigabytes free of 994 gigabytes")
        let backup = Fixture.volume("Backup", instance: "2", free: 1.2e12, total: .known(2_000_000_000_000))
        #expect(space(backup).line?.spoken == "1.2 terabytes free of 2.0 terabytes")
    }

    /// More free space than there is space cannot be right: the free figure is "—" and no bar is drawn.
    @Test func `free space above the total is a dash with no bar`() {
        let space = space(Fixture.volume("Odd", instance: "1", free: 600e9, total: .known(500_000_000_000)))
        #expect(space.line == DropdownDetail(
            shown: "— free of 500 GB",
            spoken: "no valid reading free of 500 gigabytes"
        ))
        #expect(space.usedShare == nil)
        #expect(space.state == nil)
    }

    struct DashCase: Sendable {
        let free: Double
        let total: Int64
        let shown: String
        let spoken: String
    }

    /// A figure that cannot be right in its own right takes the dash, whichever it is.
    @Test(arguments: [
        DashCase(free: -5, total: 500_000_000_000, shown: freeDash, spoken: freeDashSpoken),
        DashCase(free: .nan, total: 500_000_000_000, shown: freeDash, spoken: freeDashSpoken),
        DashCase(free: 1e30, total: 500_000_000_000, shown: freeDash, spoken: freeDashSpoken),
        DashCase(free: 100e9, total: 0, shown: "100 GB free of —", spoken: "100 gigabytes free of no valid reading"),
        DashCase(free: 100e9, total: -1, shown: "100 GB free of —", spoken: "100 gigabytes free of no valid reading"),
    ])
    func `a figure that cannot be right is a dash and the bar is left out`(_ value: DashCase) {
        let space = space(Fixture.volume("Odd", instance: "1", free: value.free, total: .known(value.total)))
        #expect(space.line == DropdownDetail(shown: value.shown, spoken: value.spoken))
        #expect(space.usedShare == nil)
    }

    private nonisolated static let freeDash = "— free of 500 GB"
    private nonisolated static let freeDashSpoken = "no valid reading free of 500 gigabytes"

    struct StateCase: Sendable {
        let available: VitalMetric
        let shown: VitalReadout.Shown
        let spoken: String
    }

    /// A volume whose space is not known has no line, no bar and its state in their place: never a zero, and never a
    /// full or an empty bar.
    @Test func `a volume whose space is not known shows its state and no bar`() throws {
        let gap = try #require(ObservationGap(
            from: Fixture.now.addingTimeInterval(-5),
            to: Fixture.now,
            reason: .sourceFailed
        ))
        let inGap = VitalMetric(unit: .bytes, availability: .available, series: VitalSeries(
            readInterval: 10,
            points: [VitalPoint(time: Fixture.now.addingTimeInterval(-20), reading: .known(412e9))],
            gaps: [gap]
        ))
        let notCovered = VitalMetric(unit: .bytes, availability: .available, series: VitalSeries(
            readInterval: 10,
            points: [VitalPoint(time: Fixture.now.addingTimeInterval(-1), reading: .unknown(.notCovered))]
        ))
        let none = { (availability: VitalAvailability) in
            VitalMetric(unit: .bytes, availability: availability, series: .empty)
        }
        let cases = [
            StateCase(available: Fixture.size(nil), shown: .placeholderBlock, spoken: "not read yet"),
            StateCase(available: none(.notAnsweredYet), shown: .placeholderBlock, spoken: "not read yet"),
            StateCase(available: none(.unavailable(nil)), shown: .word("Unavailable"), spoken: "not available"),
            StateCase(available: notCovered, shown: .word("Unavailable"), spoken: "not available"),
            StateCase(available: inGap, shown: .word("No reading"), spoken: "no reading right now"),
            StateCase(
                available: Fixture.size(412e9, age: 600),
                shown: .word("No reading"),
                spoken: "no reading right now"
            ),
        ]
        for value in cases {
            let space = space(Fixture.volume("Disk", instance: "1", available: value.available))
            #expect(space.state?.shown == value.shown, "\(value.spoken)")
            #expect(space.state?.spoken == value.spoken)
            #expect(space.line == nil)
            #expect(space.usedShare == nil)
        }
    }

    @Test func `a total that is not known is a state with no bar`() {
        let missing = space(Fixture.volume("Disk", instance: "1", total: .unknown(.notReported)))
        #expect(missing.state?.shown == .word("No reading"))
        #expect(missing.state?.spoken == "no reading right now")
        let unavailable = space(Fixture.volume("Disk", instance: "1", total: .unknown(.notCovered)))
        #expect(unavailable.state?.shown == .word("Unavailable"))
        #expect(missing.line == nil && unavailable.line == nil)
        #expect(missing.usedShare == nil && unavailable.usedShare == nil)
    }

    /// Only a volume that says it is not inside the Mac is "external".
    @Test func `external is a volume known not to be internal`() {
        #expect(Fixture.volume("A", instance: "1", isInternal: false).isExternal)
        #expect(!Fixture.volume("A", instance: "1", isInternal: true).isExternal)
        #expect(!Fixture.volume("A", instance: "1", isInternal: nil).isExternal, "unknown is not external")
    }
}
