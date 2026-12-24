// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// What VoiceOver reads for one element: its label, its value and, where it has one, a hint.
struct SpokenElement: Hashable {
    let label: String
    var value = ""
    var hint: String?
}

extension View {
    /// Gives the view the element's label, value and hint.
    func spoken(_ element: SpokenElement) -> some View {
        accessibilityLabel(element.label)
            .accessibilityValue(element.value)
            .accessibilityHint(element.hint ?? "")
    }
}

/// What VoiceOver reads for the parts of a dropdown that are put together from more than one piece (copy guide §5).
///
/// The views attach these and compose nothing themselves, so every spoken label, value and hint is pinned by a test
/// that calls the function. Whether a view attaches the right one is checked in the accessibility pass (M1-17).
enum DropdownSpoken {
    // MARK: Header

    /// The header as one heading: the metric's name, then its value and the second line ("CPU", "23%, 12 cores").
    static func header(_ title: String, readout: VitalReadout, detail: DropdownDetail?) -> SpokenElement {
        SpokenElement(label: title, value: VitalsText.listing([readout.spoken] + (detail.map { [$0.spoken] } ?? [])))
    }

    /// The back button that returns to Glance.
    static let back = SpokenElement(label: DropdownText.back)

    // MARK: CPU (A7a)

    /// The per-core bars: "12 cores, from 6% to 44%", and how many have no reading.
    static func cores(_ values: [Double?], formatter: SightFormatter) -> SpokenElement {
        let known = values.compactMap(\.self)
        let missing = values.count - known.count
        return SpokenElement(label: DropdownText.cores, value: DropdownText.coresSpoken(
            count: DropdownText.coreCount(formatter.count(values.count), isOne: values.count == 1),
            lowest: known.min().map { formatter.spokenPercent(fraction: $0) },
            highest: known.max().map { formatter.spokenPercent(fraction: $0) },
            missing: missing > 0 ? formatter.count(missing) : nil
        ))
    }

    /// The bar that splits CPU time, with both figures: "User, 17%, System, 6%".
    static func userAndSystem(user: VitalReadout, system: VitalReadout) -> SpokenElement {
        SpokenElement(
            label: DropdownText.userAndSystem,
            value: VitalsText.listing([DropdownText.user, user.spoken, DropdownText.system, system.spoken])
        )
    }

    /// The load averages: "2.41 over 1 minute, 2.18 over 5 minutes, 1.96 over 15 minutes". Three of the same state
    /// without a value are read once, as they are drawn once.
    static func loadAverages(_ loads: [VitalReadout]) -> SpokenElement {
        let shared = loads.count > 1 && loads.allSatisfy { $0.shown == loads.first?.shown }
            && !loads.contains { $0.hasValue }
        let values = shared ? Array(loads.prefix(1)) : loads
        return SpokenElement(label: DropdownText.loadAverage, value: DropdownText.loadSpoken(values.map(\.spoken)))
    }

    // MARK: Memory (A7b)

    /// The pressure: "Pressure", then its level or the state in its place.
    static func pressure(_ readout: VitalReadout) -> SpokenElement {
        SpokenElement(label: DropdownText.pressure, value: readout.spoken)
    }

    /// The bar of installed memory, with each part now: "Memory in use", "Of 24 gigabytes: App, 9.8 gigabytes,
    /// Wired, 3.1 gigabytes, Compressed, 1.7 gigabytes". `nil` while installed memory is unknown.
    static func memoryBar(_ model: MemoryDropdown, formatter: SightFormatter) -> SpokenElement? {
        guard case let .known(installed) = model.installed,
              let whole = formatter.installedMemoryQuantity(installed)?.spokenText
        else { return nil }
        let parts = [
            (DropdownText.app, model.app), (DropdownText.wired, model.wired),
            (DropdownText.compressed, model.compressed),
        ].map { label, metric in
            let now = VitalReadout.dropdownValue(metric, at: model.now, formatter: formatter)
            return VitalsText.listing([label, now.spoken])
        }
        return SpokenElement(
            label: DropdownText.memoryInUse,
            value: DropdownText.memoryBarSpoken(installed: whole, parts: parts)
        )
    }

    // MARK: Top users

    /// A top user's row: its name, then its figure and, when its bar is a share of the Mac's figure (`whole`), what
    /// of ("Xcode", "5%, 22% of CPU in use"). A figure above the whole is read alone; one that cannot be right reads
    /// as M1-11 reads such a value, "no valid reading", with no share (`RowBar`).
    static func row(
        _ item: ProcessList.Row,
        measure: ProcessList.Measure,
        whole: Double?,
        formatter: SightFormatter
    ) -> SpokenElement {
        let bar = RowBar(figure: item.figure, whole: whole, unit: measure.unit)
        return SpokenElement(
            label: ProcessList.shownName(item.name),
            value: DropdownText.rowSpoken(
                measure.readout(.known(item.figure), formatter: formatter).spoken,
                share: bar?.spokenShare.map { formatter.spokenPercent(fraction: $0) },
                of: measure
            )
        )
    }

    /// The chevron that opens or closes a row: "Show the processes behind Xcode", "Hide the processes behind Xcode".
    static func openButton(name: String, isOpen: Bool) -> SpokenElement {
        SpokenElement(label: isOpen ? DropdownText.hideProcesses(name) : DropdownText.showProcesses(name))
    }

    /// Whose processes a list covers, as every list says it: "Covers", "Your processes".
    static func covers(_ scope: ProcessList.Scope) -> SpokenElement {
        let words = switch scope {
        case .yourProcesses: DropdownText.yourProcesses
        case .allProcesses: DropdownText.allProcesses
        }
        return SpokenElement(label: DropdownText.covers, value: words)
    }

    /// What a list covers, a row and an element each, read as drawn: "Covers", "Your processes"; "Could not be
    /// read", "214"; and, when some have no figure yet, "Not measured yet" with their count (decision #33).
    static func coverage(_ list: ProcessList, formatter: SightFormatter) -> [SpokenElement] {
        var lines = [
            covers(list.scope),
            SpokenElement(label: DropdownText.couldNotBeRead, value: formatter.count(list.notReadable)),
        ]
        if list.unranked > 0 {
            lines.append(SpokenElement(label: DropdownText.notMeasuredYet, value: formatter.count(list.unranked)))
        }
        return lines
    }

    /// The CPU that no listed process accounts for, with its explanation as a hint: "Not in this list", "7%".
    static func notInList(_ figure: Observed<Double>, formatter: SightFormatter) -> SpokenElement {
        SpokenElement(
            label: DropdownText.notInList,
            value: ProcessList.Measure.cpu.readout(figure, formatter: formatter).spoken,
            hint: DropdownText.notInListHelp
        )
    }
}
