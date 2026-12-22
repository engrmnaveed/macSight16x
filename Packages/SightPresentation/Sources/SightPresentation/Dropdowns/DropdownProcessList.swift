// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI
import SightVitals

/// A dropdown's top users (A7a, A7b, A7d, A7e) from one pass of the per-process sampler (docs/engineering/views.md
/// §6.7; decision #33: each list says whose processes it covers). The network dropdown has none.
///
/// - **Rows.** The five apps and lone processes with the largest known figure, as the snapshot ranks them (ties by
///   their first process), each app with its four largest processes and how many more it has; a lone process has none
///   to show. An app whose figure is not known yet, as on a process's first pass, has no place and is counted in
///   `unranked`, never shown as zero.
/// - **Figures.** CPU is a share of the whole Mac's, the cores used divided by the core count (as A7a and System's
///   lists do), so the list is not read yet until the core count is; memory is the footprint in bytes; disk is the
///   bytes read and written per second, together; power is the CPU's energy in watts.
/// - **What it covers.** Whose processes (`scope`) and how many could not be read; for CPU alone, the share of the
///   Mac's CPU that no listed process accounts for, unknown on a first pass and after a hole.
/// - **Age.** The list says "right now", so a pass stands for now only while it is no older than
///   `SystemProcessLists.maximumAge` and not dated after now; otherwise, and before the first pass, the list is not
///   reported. A pass that could read no process at all cannot be read.
enum DropdownProcessList {
    /// The list a dropdown shows at `now` from the latest pass, or `nil` before the first; not covered for a dropdown
    /// that has none, whatever the pass.
    static func list(
        _ kind: DropdownKind,
        pass: ProcessSnapshot?,
        cores: Observed<Int>,
        at now: Date
    ) -> Observed<ProcessList> {
        guard kind.topUsersMeasure != nil else { return .unknown(.notCovered) }
        guard let pass, standsForNow(pass, at: now) else { return .unknown(.notReported) }
        return made(kind, from: pass, cores: cores)
    }

    /// Whether a pass stands for now: no older than three of the per-process sampler's intervals while a list is
    /// shown, and not dated after now.
    static func standsForNow(_ pass: ProcessSnapshot, at now: Date) -> Bool {
        let age = now.timeIntervalSince(pass.time)
        return age >= 0 && age <= SystemProcessLists.maximumAge
    }

    /// The list made from a pass, whatever its age.
    static func made(_ kind: DropdownKind, from pass: ProcessSnapshot, cores: Observed<Int>) -> Observed<ProcessList> {
        guard let measure = kind.topUsersMeasure, pass.coverage.read > 0 || !pass.processes.isEmpty else {
            return .unknown(.notCovered)
        }
        let figure: (Observed<Double>) -> Observed<Double>
        switch measure {
        case .cpu:
            switch cores {
            case let .known(count) where count > 0:
                figure = { cpu in cpu.map { $0 / Double(count) } }
            case .known:
                return .unknown(.notReported)
            case let .unknown(reason):
                return .unknown(reason)
            }
        case .memory, .disk, .energy:
            figure = { $0 }
        }
        let ranking = pass.topGroups(ProcessList.maximumRows, by: measure)
        let processes = Dictionary(pass.processes.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        let rows = ranking.entries.compactMap { group -> ProcessList.Row? in
            guard case let .known(value) = figure(group.value(of: measure)) else { return nil }
            let members = group.app == nil ? [] : Self.members(of: group, processes, measure, figure)
            return ProcessList.Row(
                id: id(of: group),
                name: name(of: group, processes),
                figure: value,
                members: Array(members.prefix(ProcessList.maximumMembers)),
                moreMembers: max(members.count - ProcessList.maximumMembers, 0)
            )
        }
        return .known(ProcessList(
            measure: shown(measure),
            rows: rows,
            scope: pass.scope == .allProcesses ? .allProcesses : .yourProcesses,
            notReadable: pass.coverage.notReadable,
            unranked: ranking.unranked,
            notInList: measure == .cpu ? figure(pass.unattributedCPU) : nil
        ))
    }

    /// The view's word for what a list is ranked by.
    private static func shown(_ measure: ProcessMeasure) -> ProcessList.Measure {
        switch measure {
        case .cpu: .cpu
        case .memory: .memory
        case .disk: .disk
        case .energy: .power
        }
    }

    /// An app's processes, the largest figure first, those with no known figure last, ties by pid and start.
    private static func members(
        of group: ProcessGroup,
        _ processes: [ProcessKey: ProcessUsage],
        _ measure: ProcessMeasure,
        _ figure: (Observed<Double>) -> Observed<Double>
    ) -> [ProcessList.Member] {
        let members = group.processes.compactMap { processes[$0] }.map { process in
            ProcessList.Member(id: process.key, name: process.name, figure: figure(process.value(of: measure)))
        }
        return members.sorted { first, second in
            switch (known(first.figure), known(second.figure)) {
            case let (one?, other?) where one != other: one > other
            case (.some, nil): true
            case (nil, .some): false
            default: (first.id.pid, first.id.startMicroseconds) < (second.id.pid, second.id.startMicroseconds)
            }
        }
    }

    private static func id(of group: ProcessGroup) -> ProcessList.RowID {
        switch group.id {
        case let .app(path): .app(path)
        case let .process(key): .process(key)
        }
    }

    /// An app's folder name, or a lone process's name; unknown when the process was not read.
    private static func name(
        of group: ProcessGroup,
        _ processes: [ProcessKey: ProcessUsage]
    ) -> Observed<ObservedString> {
        if let app = group.app {
            return .known(app.name)
        }
        return group.processes.first.flatMap { processes[$0]?.name } ?? .unknown(.notReported)
    }

    private static func known(_ figure: Observed<Double>) -> Double? {
        guard case let .known(value) = figure, value.isFinite else { return nil }
        return value
    }
}
