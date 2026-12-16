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
