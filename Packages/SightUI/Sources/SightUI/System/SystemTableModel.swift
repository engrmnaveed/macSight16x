// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// A top user's three figures as they are drawn and read: CPU, memory and power.
struct SystemFigures {
    let cpu: VitalReadout
    let memory: VitalReadout
    let power: VitalReadout
}

/// What System's table of top users draws and says, worked out from its input and the formatter, so the words and
/// the numbers are checked by tests that never draw.
struct SystemTableModel {
    /// One process under an open app.
    struct Process: Identifiable {
        let id: ProcessKey
        let name: String
        /// "PID 47102": shown from 16× only.
        let pid: String
        let cpu: VitalReadout
        let memory: VitalReadout
        let power: VitalReadout

        /// What VoiceOver reads: the name, then the pid from 16× and each figure with its label.
        func spoken(showsPID: Bool) -> SpokenElement {
            SystemSpoken.process(
                name: name,
                pid: showsPID ? pid : nil,
                figures: SystemFigures(cpu: cpu, memory: memory, power: power)
            )
        }
    }

    /// One app or lone process.
    struct Row: Identifiable {
        let id: ProcessList.RowID
        let name: String
        let isApp: Bool
        /// How many processes it has, formatted, or `nil` when that is not known.
        let processCount: String?
        let cpu: VitalReadout
        let memory: VitalReadout
        let power: VitalReadout
        let canOpen: Bool
        let members: [Process]
        /// "4 more", under an open row, or `nil` when it has no more.
        let more: String?
        let spoken: SpokenElement
    }

    /// What the table's body is.
    enum Body {
        /// Up to five rows.
        case rows([Row])
        /// Nothing has been read yet: skeleton rows.
        case notRead
        /// The per-process figures cannot be read.
        case unavailable
    }

    /// What a list covers, each as a label and a value (decision #33).
    struct Coverage {
        let scope: SpokenElement
        let notReadable: SpokenElement
    }

    let body: Body
    /// "33 more apps", or `nil` when there are no more.
    let moreApps: String?
    let coverage: Coverage?

    /// The table for what the overview holds.
    init(_ users: Observed<SystemTopUsers>, formatter: SightFormatter) {
        switch users {
        case .unknown(.notReported):
            body = .notRead
            moreApps = nil
            coverage = nil
        case .unknown(.notCovered):
            body = .unavailable
            moreApps = nil
            coverage = nil
        case let .known(table):
            body = .rows(table.rows.map { Self.row($0, formatter: formatter) })
            moreApps = table.moreApps > 0
                ? SystemText.moreApps(formatter.count(table.moreApps), isOne: table.moreApps == 1)
                : nil
            let scope = switch table.scope {
            case .yourProcesses: DropdownText.yourProcesses
            case .allProcesses: DropdownText.allProcesses
            }
            coverage = Coverage(
                scope: SpokenElement(label: DropdownText.covers, value: scope),
                notReadable: SpokenElement(
                    label: DropdownText.couldNotBeRead,
                    value: formatter.count(table.notReadable)
                )
            )
        }
    }

    private static func row(_ row: SystemTableRow, formatter: SightFormatter) -> Row {
        let name = ProcessList.shownName(row.name)
        let cpu = SystemFigure.cpu.readout(row.cpu, formatter: formatter)
        let memory = SystemFigure.memory.readout(row.memory, formatter: formatter)
        let power = SystemFigure.power.readout(row.power, formatter: formatter)
        var isApp = false
        if case .app = row.id {
            isApp = true
        }
        return Row(
            id: row.id,
            name: name,
            isApp: isApp,
            processCount: row.processCount.map { formatter.count($0) },
            cpu: cpu,
            memory: memory,
            power: power,
            canOpen: row.canOpen,
            members: row.members.map { member in
                Process(
                    id: member.id,
                    name: ProcessList.shownName(member.name),
                    pid: SystemText.pid(String(member.id.pid)),
                    cpu: SystemFigure.cpu.readout(member.cpu, formatter: formatter),
                    memory: SystemFigure.memory.readout(member.memory, formatter: formatter),
                    power: SystemFigure.power.readout(member.power, formatter: formatter)
                )
            },
            more: row.moreMembers > 0 ? DropdownText.more(formatter.count(row.moreMembers)) : nil,
            spoken: SystemSpoken.tableRow(
                name: name,
                processCount: row.processCount,
                figures: SystemFigures(cpu: cpu, memory: memory, power: power),
                formatter: formatter
            )
        )
    }
}
