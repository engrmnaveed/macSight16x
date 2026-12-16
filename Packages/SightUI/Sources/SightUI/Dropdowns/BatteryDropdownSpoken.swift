// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What VoiceOver reads for the parts of the battery dropdown that are its own (copy guide §5). The header, the chart
/// and the top users are read by the shared pieces (`DropdownSpoken`, `VitalChart`), with the words of this dropdown
/// handed to them.
///
/// The view attaches these and composes nothing itself, so each is pinned by a test that calls the function. Whether
/// the view attaches the right one is checked in the accessibility pass (M1-17).
enum BatteryDropdownSpoken {
    /// A row of the breakdown as one element, its label then its value, as it is drawn: "Time left", "5 h 12 min";
    /// "Maximum capacity", "91%"; "Condition", "Good". A value that is not read yet, has no reading or cannot be right
    /// reads as every vital does ("not read yet", "no reading right now", "no valid reading").
    static func row(_ row: BatteryDropdown.Row) -> SpokenElement {
        SpokenElement(label: row.label, value: row.readout.spoken)
    }
}
