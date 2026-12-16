// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// What VoiceOver reads for the parts of the disk dropdown that are put together from more than one piece (copy
/// guide §5), as `DropdownSpoken` does for the others. The view attaches these and composes nothing itself, so every
/// label and value is pinned by a test that calls the function.
enum DiskDropdownSpoken {
    /// A volume as one element: its name, then whether it is external, then its free space beside its size or, where
    /// that is not known, the state in its place: "Backup", "external, 1.2 terabytes free of 2.0 terabytes". What is
    /// read is what is drawn; the bar says nothing more, as it is the same figure.
    static func volume(
        _ volume: DiskDropdown.Volume,
        window: DateInterval,
        formatter: SightFormatter
    ) -> SpokenElement {
        let space = volume.space(window: window, formatter: formatter)
        let figures = space.line?.spoken ?? space.state?.spoken
        let parts = [volume.isExternal ? DiskDropdownText.external : nil, figures].compactMap(\.self)
        return SpokenElement(label: volume.shownName, value: VitalsText.listing(parts))
    }

    /// The list of volumes when there is none to show: "Volumes", then why.
    static func volumesState(_ reason: UnknownReason) -> SpokenElement {
        switch reason {
        case .notReported:
            SpokenElement(label: DiskDropdownText.volumes, value: VitalsText.notReadYetSpoken)
        case .notCovered:
            SpokenElement(label: DiskDropdownText.volumes, value: VitalsText.unavailableSpoken(nil))
        }
    }

    /// A rate beside its legend key: "Read", "18 megabytes per second".
    static func rate(_ label: String, _ readout: VitalReadout) -> SpokenElement {
        SpokenElement(label: label, value: readout.spoken)
    }
}
