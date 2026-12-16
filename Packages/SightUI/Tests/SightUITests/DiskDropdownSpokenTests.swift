// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// What VoiceOver reads for each part of the disk dropdown that is put together from more than one piece (copy guide
/// §5), pinned word for word. Whether a view attaches each one is checked in the accessibility pass (M1-17).
@MainActor
struct DiskDropdownSpokenTests {
    private let formatter = VitalsFixture.formatter
    private typealias Fixture = DiskDropdownFixture

    private func spoken(_ volume: DiskDropdown.Volume) -> SpokenElement {
        DiskDropdownSpoken.volume(volume, window: Fixture.window, formatter: formatter)
    }

    // MARK: Header

    /// The name, then the value and the second line: one heading.
    @Test func `the header reads the name, the free space and the size`() {
        let model = DiskDropdownSamples.disk
        #expect(DropdownSpoken.header(
            DiskDropdownText.disk,
            readout: model.headerReadout(formatter),
            detail: model.detail(formatter)
        ) == SpokenElement(label: "Disk", value: "412 gigabytes, free of 994 gigabytes"))
        let states = DiskDropdownSamples.diskStates
        #expect(DropdownSpoken.header(
            DiskDropdownText.disk,
            readout: states.headerReadout(formatter),
            detail: states.detail(formatter)
        ) == SpokenElement(label: "Disk", value: "no reading right now, free of 994 gigabytes"))
        let none = Fixture.dropdown(.unknown(.notReported))
        #expect(DropdownSpoken.header(
            DiskDropdownText.disk,
            readout: none.headerReadout(formatter),
            detail: none.detail(formatter)
        ) == SpokenElement(label: "Disk", value: "not read yet"))
    }

    // MARK: Volumes

    /// A volume is one element: its name, then whether it is external and its line.
    @Test func `a volume is read with its name, external and its free space`() {
        #expect(spoken(Fixture.volume("Macintosh HD", instance: "1", startup: true))
            == SpokenElement(label: "Macintosh HD", value: "412 gigabytes free of 994 gigabytes"))
        #expect(spoken(Fixture.volume(
            "Backup",
            instance: "2",
            isInternal: false,
            free: 1.2e12,
            total: .known(2_000_000_000_000)
        )) == SpokenElement(label: "Backup", value: "external, 1.2 terabytes free of 2.0 terabytes"))
    }

    /// Unknown is not external; a name with nothing readable is read as the words that stand for it.
    @Test func `a volume that may be external is not read as external`() {
        #expect(spoken(Fixture.volume("Card", instance: "1", isInternal: nil))
            == SpokenElement(label: "Card", value: "412 gigabytes free of 994 gigabytes"))
        #expect(spoken(Fixture.volume(nil, instance: "2", isInternal: false))
            == SpokenElement(label: "No readable name", value: "external, 412 gigabytes free of 994 gigabytes"))
        // A name of nothing but characters that cannot be shown reads the same words as one the system did not give.
        #expect(spoken(Fixture.volume("\u{200B}\u{0007}", instance: "3")).label == "No readable name")
    }

    /// Where the space is not known the state is read in the line's place, and where a figure cannot be right the
    /// words for that, as the header does.
    @Test func `a volume reads its state or its figure that cannot be right`() {
        let value = { (volume: DiskDropdown.Volume) in spoken(volume).value }
        #expect(value(Fixture.volume("A", instance: "1", free: nil)) == "not read yet")
        #expect(value(Fixture.volume("A", instance: "1", isInternal: false, free: nil)) == "external, not read yet")
        let unavailable = VitalMetric(unit: .bytes, availability: .unavailable(nil), series: .empty)
        #expect(value(Fixture.volume("A", instance: "1", available: unavailable)) == "not available")
        #expect(value(Fixture.volume("A", instance: "1", free: 412e9, total: .unknown(.notReported)))
            == "412 gigabytes free")
        #expect(value(Fixture.volume("A", instance: "1", isInternal: false, free: 80e9, total: .unknown(.notCovered)))
            == "external, 80 gigabytes free")
        #expect(value(Fixture.volume("A", instance: "1", free: 600e9, total: .known(500_000_000_000)))
            == "no valid reading free of 500 gigabytes")
    }

    /// Before the volumes are read, and where they cannot be, the list is one element that says so.
    @Test func `the volumes before they are read, or where they cannot be`() {
        #expect(DiskDropdownSpoken.volumesState(.notReported)
            == SpokenElement(label: "Volumes", value: "not read yet"))
        #expect(DiskDropdownSpoken.volumesState(.notCovered)
            == SpokenElement(label: "Volumes", value: "not available"))
    }

    // MARK: Rates

    @Test func `the read and write rates are read with their names`() {
        let model = DiskDropdownSamples.disk
        #expect(DiskDropdownSpoken.rate(DiskDropdownText.read, model.rateReadout(model.read, formatter))
            == SpokenElement(label: "Read", value: "18 megabytes per second"))
        #expect(DiskDropdownSpoken.rate(DiskDropdownText.write, model.rateReadout(model.write, formatter))
            == SpokenElement(label: "Write", value: "6.0 megabytes per second"))
        let states = DiskDropdownSamples.diskStates
        #expect(DiskDropdownSpoken.rate(DiskDropdownText.read, states.rateReadout(states.read, formatter)).value
            == "no reading right now")
        #expect(DiskDropdownSpoken.rate(DiskDropdownText.write, states.rateReadout(states.write, formatter)).value
            == "not read yet")
    }

    /// The chart reads each series now and its highest point, with the unit the rates are written in.
    @Test func `the chart reads the read and write rates and their highest points`() {
        let model = DiskDropdownSamples.disk
        let series = [
            ChartSeries(label: DiskDropdownText.read, metric: model.read, line: .solid),
            ChartSeries(label: DiskDropdownText.write, metric: model.write, line: .dashed),
        ]
        // US English puts a narrow no-break space before "AM".
        #expect(VitalChart.spoken(series, window: model.window, formatter: formatter)
            == "Read, 18 megabytes per second, highest 52 megabytes per second at 9:14\u{202F}AM. "
            + "Write, 6.0 megabytes per second, highest 24 megabytes per second at 9:14\u{202F}AM.")
        #expect(DropdownText.chart(DiskDropdownText.disk, span: .lastHour) == "Disk, last hour")
    }

    // MARK: Words

    /// The fixed words, as the frame and the proposals in views.md §6.8 have them.
    @Test func `the fixed words`() {
        #expect(DiskDropdownText.disk == "Disk")
        #expect(DiskDropdownText.read == "Read")
        #expect(DiskDropdownText.write == "Write")
        #expect(DiskDropdownText.external == "external")
        #expect(DiskDropdownText.volumes == "Volumes")
        #expect(DiskDropdownText.freeOf("412 GB", "994 GB") == "412 GB free of 994 GB")
        #expect(DiskDropdownText.freeOfTotal("994 GB") == "free of 994 GB")
        #expect(DiskDropdownText.free("80 GB") == "80 GB free")
        #expect(DropdownText.detail(of: .disk) == "by app · reading and writing now")
    }
}
