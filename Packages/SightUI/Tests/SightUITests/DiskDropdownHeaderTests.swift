// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// The disk dropdown's header (A7d: the startup volume's free space and size), its rates, its list of top users, and
/// what printing a model may say. A volume's own figures are in `DiskDropdownModelTests`.
@MainActor
struct DiskDropdownHeaderTests {
    private let formatter = VitalsFixture.formatter
    private typealias Fixture = DiskDropdownFixture

    /// A readout's number and unit as one text, or `nil` for a readout that is not a quantity.
    private func text(_ readout: VitalReadout) -> String? {
        if case let .quantity(quantity) = readout.shown {
            quantity.text
        } else {
            nil
        }
    }

    // MARK: The header

    @Test func `the header is the startup volume's free space and its size`() {
        let model = Fixture.dropdown([
            Fixture.volume("Backup", instance: "1", isInternal: false, free: 1.2e12, total: .known(2_000_000_000_000)),
            Fixture.volume("Macintosh HD", instance: "2", startup: true),
        ])
        let readout = model.headerReadout(formatter)
        #expect(text(readout) == "412 GB")
        #expect(readout.spoken == "412 gigabytes")
        #expect(model.detail(formatter) == DropdownDetail(shown: "free of 994 GB", spoken: "free of 994 gigabytes"))
        #expect(DiskDropdownSamples.disk.detail(formatter)?.shown == "free of 994 GB")
        #expect(text(DiskDropdownSamples.disk.headerReadout(formatter)) == "412 GB")
    }

    /// Without the startup volume the header cannot say; it does not take another volume's figures for it.
    @Test func `the header does not borrow another volume's figures`() {
        let model = Fixture.dropdown([Fixture.volume("Backup", instance: "1", isInternal: false)])
        #expect(model.headerReadout(formatter).shown == .word("Unavailable"))
        #expect(model.headerReadout(formatter).spoken == "not available")
        #expect(model.detail(formatter) == nil)
    }

    @Test func `the header before the volumes are read, and where they cannot be`() {
        let notRead = Fixture.dropdown(.unknown(.notReported))
        #expect(notRead.headerReadout(formatter).shown == .placeholderBlock)
        #expect(notRead.headerReadout(formatter).spoken == "not read yet")
        #expect(notRead.detail(formatter) == nil)
        let unavailable = Fixture.dropdown(.unknown(.notCovered))
        #expect(unavailable.headerReadout(formatter).shown == .word("Unavailable"))
        #expect(unavailable.detail(formatter) == nil)
        #expect(Fixture.dropdown([]).headerReadout(formatter).shown == .word("Unavailable"))
    }

    /// Free space that is above the size cannot be right, in the header as in the row; the size itself is fine.
    @Test func `the header's dash and second line when the free space cannot be right`() {
        let model = Fixture.dropdown([
            Fixture.volume("Macintosh HD", instance: "1", startup: true, free: 1e12, total: .known(994_000_000_000)),
        ])
        #expect(model.headerReadout(formatter).shown == .invalid)
        #expect(model.headerReadout(formatter).spoken == "no valid reading")
        #expect(model.detail(formatter)?.shown == "free of 994 GB")
    }

    /// Every free figure that cannot be right is the dash in the header: above the size, below zero, not a number, out
    /// of range.
    @Test(arguments: [600e9, -5, .nan, 1e30, -.infinity])
    func `the header's value is a dash for every free figure that cannot be right`(free: Double) {
        let model = Fixture.dropdown([
            Fixture.volume("Disk", instance: "1", startup: true, free: free, total: .known(500_000_000_000)),
        ])
        #expect(model.headerReadout(formatter).shown == .invalid)
        #expect(model.headerReadout(formatter).spoken == "no valid reading")
        #expect(model.detail(formatter)?.shown == "free of 500 GB")
    }

    /// Where the startup volume's free space is unavailable for a cause, the header keeps the cause as its help tag
    /// (the scaffold attaches `readout.help`); with no cause there is none.
    @Test(arguments: VitalUnavailableReason.allCases)
    func `the header keeps the cause of an unavailable free figure as its help tag`(reason: VitalUnavailableReason) {
        let unavailable = VitalMetric(unit: .bytes, availability: .unavailable(reason), series: .empty)
        let model = Fixture.dropdown([Fixture.volume("Disk", instance: "1", startup: true, available: unavailable)])
        let readout = model.headerReadout(formatter)
        #expect(readout.shown == .word("Unavailable"))
        #expect(readout.help == VitalsText.unavailableHelp(reason))
        #expect(readout.help?.isEmpty == false)
        #expect(model.detail(formatter)?.shown == "free of 994 GB", "the size stays beside a state")
        let noCause = VitalMetric(unit: .bytes, availability: .unavailable(nil), series: .empty)
        let plain = Fixture.dropdown([Fixture.volume("Disk", instance: "1", startup: true, available: noCause)])
        #expect(plain.headerReadout(formatter).help == nil)
    }

    /// Two volumes that both say they are the startup volume: the header does not choose one by name. The feed marks
    /// exactly one (views.md §6.8).
    @Test func `the header does not choose between two startup volumes`() {
        let model = Fixture.dropdown([
            Fixture.volume("Zed", instance: "1", startup: true, free: 100e9, total: .known(200_000_000_000)),
            Fixture.volume("Alpha", instance: "2", startup: true, free: 412e9),
        ])
        #expect(model.startup == nil)
        #expect(model.headerReadout(formatter).shown == .word("Unavailable"))
        #expect(model.headerReadout(formatter).spoken == "not available")
        #expect(model.detail(formatter) == nil)
        // One of them alone is the startup volume, whatever its name.
        let alone = Fixture.dropdown([
            Fixture.volume("Zed", instance: "1", startup: true, free: 100e9, total: .known(200_000_000_000)),
        ])
        #expect(text(alone.headerReadout(formatter)) == "100 GB")
    }

    /// A size that cannot be right, or is not known, leaves the second line out, and the free figure stands. A free
    /// figure that is a state keeps the size beside it.
    @Test func `the header keeps what it can`() {
        let startup = { (free: Double?, total: Observed<Int64>) in
            Fixture.dropdown([Fixture.volume("Disk", instance: "1", startup: true, free: free, total: total)])
        }
        let noTotal = startup(412e9, .known(0))
        #expect(text(noTotal.headerReadout(formatter)) == "412 GB")
        #expect(noTotal.detail(formatter) == nil)
        #expect(startup(412e9, .unknown(.notReported)).detail(formatter) == nil)
        #expect(text(startup(412e9, .unknown(.notReported)).headerReadout(formatter)) == "412 GB")
        let notRead = startup(nil, .known(994_000_000_000))
        #expect(notRead.headerReadout(formatter).shown == .placeholderBlock)
        #expect(notRead.detail(formatter)?.shown == "free of 994 GB")
    }

    // MARK: The rates

    /// Each rate is written as an exact rate, never the compact form of a tile, and every state has its words.
    @Test func `every state of a rate has its own look and words`() {
        let model = DiskDropdownSamples.disk
        #expect(text(model.rateReadout(model.read, formatter)) == "18 MB/s")
        #expect(model.rateReadout(model.read, formatter).spoken == "18 megabytes per second")
        #expect(text(model.rateReadout(model.write, formatter)) == "6.0 MB/s")
        #expect(model.rateReadout(model.write, formatter).spoken == "6.0 megabytes per second")
        #expect(text(model.rateReadout(Fixture.rate(0), formatter)) == "0 bytes/s", "idle is a rate, not a missing one")
        #expect(text(model.rateReadout(Fixture.rate(500), formatter)) == "500 bytes/s")
        #expect(model.rateReadout(Fixture.rate(-1), formatter).shown == .invalid)
        #expect(model.rateReadout(Fixture.rate(-1), formatter).spoken == "no valid reading")
        let states = DiskDropdownSamples.diskStates
        #expect(states.rateReadout(states.read, formatter).shown == .word("No reading"))
        #expect(states.rateReadout(states.write, formatter).shown == .placeholderBlock)
        let unavailable = VitalMetric(unit: .bytesPerSecond, availability: .unavailable(nil), series: .empty)
        #expect(model.rateReadout(unavailable, formatter).shown == .word("Unavailable"))
    }

    /// The Write rate is fed the write metric and the Read rate the read one, in the chart and in the row of rates: the
    /// two differ in the sample (18 and 6.0 MB/s), so a swap or a repeat shows.
    @Test func `the read and write rates come from the read and write metrics`() {
        let model = DiskDropdownSamples.disk
        let series = model.chartSeries
        #expect(series.map(\.label) == ["Read", "Write"])
        #expect(series.map(\.line) == [.solid, .dashed])
        #expect(series[0].metric == model.read && series[1].metric == model.write)
        #expect(model.read != model.write)
        let rows = model.rateRows(formatter)
        #expect(rows.map(\.label) == ["Read", "Write"])
        #expect(rows.map(\.line) == [.solid, .dashed])
        #expect(rows.map { text($0.readout) } == ["18 MB/s", "6.0 MB/s"])
        // In the states the two are in different states, so each row shows its own.
        let states = DiskDropdownSamples.diskStates
        #expect(states.rateRows(formatter).map(\.readout.shown) == [.word("No reading"), .placeholderBlock])
    }

    /// A rate that is unavailable for a cause carries it as its help tag; one with no cause has none.
    @Test(arguments: VitalUnavailableReason.allCases)
    func `a rate that is unavailable carries its cause as its help tag`(reason: VitalUnavailableReason) {
        let unavailable = VitalMetric(unit: .bytesPerSecond, availability: .unavailable(reason), series: .empty)
        let model = Fixture.dropdown(.known([]), read: unavailable, write: Fixture.rate(1e6))
        let rows = model.rateRows(formatter)
        #expect(rows[0].readout.shown == .word("Unavailable"))
        #expect(rows[0].readout.help == VitalsText.unavailableHelp(reason))
        #expect(rows[1].readout.help == nil, "a rate with a value has no help tag")
        let noCause = VitalMetric(unit: .bytesPerSecond, availability: .unavailable(nil), series: .empty)
        #expect(Fixture.dropdown(.known([]), read: noCause).rateRows(formatter)[0].readout.help == nil)
    }

    // MARK: Top users

    /// The list is of disk reads and writes. Another measure's list is not shown under this heading; what is not
    /// known is passed on as it is.
    @Test func `the top users are a list of disk`() {
        let list = { (measure: ProcessList.Measure) in
            ProcessList(measure: measure, rows: [], scope: .yourProcesses, notReadable: 0, unranked: 0, notInList: nil)
        }
        #expect(Fixture.dropdown(.known([]), topUsers: .known(list(.cpu))).topUsers == .unknown(.notCovered))
        #expect(Fixture.dropdown(.known([]), topUsers: .known(list(.memory))).topUsers == .unknown(.notCovered))
        #expect(Fixture.dropdown(.known([]), topUsers: .known(list(.power))).topUsers == .unknown(.notCovered))
        #expect(Fixture.dropdown(.known([]), topUsers: .known(list(.disk))).topUsers == .known(list(.disk)))
        #expect(Fixture.dropdown(.known([]), topUsers: .unknown(.notReported)).topUsers == .unknown(.notReported))
        guard case let .known(sample) = DiskDropdownSamples.disk.topUsers else {
            Issue.record("the sample has top users")
            return
        }
        #expect(sample.measure == .disk)
        #expect(sample.notInList == nil, "disk has no \"Not in this list\"")
    }

    // MARK: Observed text

    /// A volume's name and instance are observed text: no way to print a model prints them.
    @Test func `printing a model never prints a volume's name or instance`() {
        let model = Fixture.dropdown([
            Fixture.volume("Secret Volume \u{2731}", instance: "SECRET-INSTANCE-1", startup: true),
            Fixture.volume("Another Secret", instance: "SECRET-INSTANCE-2"),
        ])
        var dumped = ""
        dump(model, to: &dumped)
        for text in [String(describing: model), String(reflecting: model), dumped] {
            #expect(!text.contains("Secret"), "a name was printed")
            #expect(!text.contains("SECRET"), "an instance was printed")
        }
        let first = Fixture.volumes(of: model).first
        #expect(first.map { String(describing: $0) } == "<volume>")
        #expect(first.map { String(reflecting: $0) } == "<volume>")
    }
}
