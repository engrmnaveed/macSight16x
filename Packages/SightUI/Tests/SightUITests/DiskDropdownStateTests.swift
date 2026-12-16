// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// What a volume says where its space is not fully known (A7d): a size that is not reported, a volume not read yet,
/// and the cause of an unavailable figure as a help tag. A volume's figures and bar are in `DiskDropdownModelTests`.
@MainActor
struct DiskDropdownStateTests {
    private let formatter = VitalsFixture.formatter
    private typealias Fixture = DiskDropdownFixture

    private func space(_ volume: DiskDropdown.Volume) -> DiskVolumeSpace {
        volume.space(window: Fixture.window, formatter: formatter)
    }

    /// A size that is not reported, for either cause, leaves the free figure that was read, alone: "80 GB free". It is
    /// never "No reading", which would say more than is true, and it has no bar, since there is no whole.
    @Test(arguments: [UnknownReason.notReported, .notCovered])
    func `a size that is not reported leaves the free figure alone`(reason: UnknownReason) {
        let space = space(Fixture.volume("Disk", instance: "1", free: 80e9, total: .unknown(reason)))
        #expect(space.line == DropdownDetail(shown: "80 GB free", spoken: "80 gigabytes free"))
        #expect(space.state == nil)
        #expect(space.usedShare == nil)
        #expect(space.help == nil)
    }

    /// With the size not reported, a free figure that cannot be right is still the dash, and one that is a state is
    /// still its state: the size says nothing about either.
    @Test func `a size that is not reported changes nothing else`() {
        let dash = space(Fixture.volume("Disk", instance: "1", free: -1, total: .unknown(.notReported)))
        #expect(dash.line == DropdownDetail(shown: "— free", spoken: "no valid reading free"))
        let notRead = space(Fixture.volume("Disk", instance: "1", free: nil, total: .unknown(.notReported)))
        #expect(notRead.state?.shown == .placeholderBlock)
        #expect(notRead.line == nil)
    }

    /// A volume not read yet is a block in the line's place, never a size: nothing it says can read "0 bytes".
    @Test func `a volume not read yet is never written as zero bytes`() {
        let volumes = [
            Fixture.volume("A", instance: "1", free: nil),
            Fixture.volume("A", instance: "2", free: nil, total: .unknown(.notReported)),
            Fixture.volume("A", instance: "3", free: nil, total: .known(0)),
        ]
        for volume in volumes {
            let space = space(volume)
            #expect(space.state?.shown == .placeholderBlock)
            #expect(space.state?.spoken == "not read yet")
            #expect(space.line == nil, "no line is made of a volume that has not been read")
            #expect(space.usedShare == nil)
            let spoken = DiskDropdownSpoken.volume(volume, window: Fixture.window, formatter: formatter)
            #expect(!spoken.value.contains("0 bytes"))
        }
        for volume in Fixture.volumes(of: DiskDropdownSamples.diskStates) {
            let shown = space(volume).line?.shown ?? ""
            #expect(!shown.contains("0 bytes"))
        }
    }

    /// A volume whose free space is unavailable for a cause carries the cause as its help tag, as the memory dropdown's
    /// pressure row does; with no cause there is none.
    @Test(arguments: VitalUnavailableReason.allCases)
    func `an unavailable volume carries its cause as its help tag`(reason: VitalUnavailableReason) {
        let unavailable = VitalMetric(unit: .bytes, availability: .unavailable(reason), series: .empty)
        let withCause = space(Fixture.volume("Disk", instance: "1", available: unavailable))
        #expect(withCause.help == VitalsText.unavailableHelp(reason))
        #expect(withCause.help?.isEmpty == false)
        let noCause = VitalMetric(unit: .bytes, availability: .unavailable(nil), series: .empty)
        #expect(space(Fixture.volume("Disk", instance: "1", available: noCause)).help == nil)
        #expect(space(Fixture.volume("Disk", instance: "1")).help == nil, "a value has no help tag")
    }
}
