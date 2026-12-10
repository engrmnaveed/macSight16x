// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals

extension SampleUsage {
    /// The one snapshot of the sample day at its "now": every process of every row of the list, the rows as groups, the
    /// coverage the guide gives, and the CPU time no process accounts for.
    static func snapshot(for scenario: DemoScenario) -> ProcessSnapshot {
        // The sample day's processes keep their own keys, so the same process has the same key in every provider.
        let sampleKeys = Dictionary(
            scenario.processes.map { ($0.key.pid, $0.key) },
            uniquingKeysWith: { first, _ in first }
        )
        let invented = Int64(scenario.dayStart.timeIntervalSince1970 * 1_000_000) + Int64(SampleDay.at(8, 0)) *
            1_000_000
        let key = { (pid: Int32) in sampleKeys[pid] ?? ProcessKey(pid: pid, startMicroseconds: invented + Int64(pid)) }

        var processes: [ProcessUsage] = []
        var groups: [ProcessGroup] = []
        for row in apps {
            let members = row.processes.map { use in
                ProcessUsage(
                    key: key(use.pid),
                    name: .known(ObservedString(use.name)),
                    path: .known(ObservedString(use.path)),
                    app: row.appBundle,
                    cpu: .known(use.share * cores),
                    memory: .known(use.memory),
                    diskRead: .known(use.read),
                    diskWrite: .known(use.write),
                    energy: .known(use.power)
                )
            }.sorted { $0.key.precedes($1.key) }
            processes += members
            groups.append(group(of: members, in: row))
        }
        processes.sort { $0.key.precedes($1.key) }
        groups.sort { ($0.processes.first ?? Self.last).precedes($1.processes.first ?? Self.last) }

        // The processor was busy for 23% of 12 cores (A7a: 17% in user mode and 6% in the kernel); what the listed
        // processes do not account for is the rest, which is the kernel's, other accounts' and short-lived work.
        let busy = (SampleVitals.cpuUser.value(secondsBeforeNow: 0) + SampleVitals.cpuSystem.value(secondsBeforeNow: 0))
            * cores
        let attributed = processes.reduce(0.0) { $0 + (value(of: $1.cpu) ?? 0) }
        return ProcessSnapshot(
            time: scenario.now,
            scope: scope,
            coverage: ProcessCoverage(read: processes.count, notReadable: notReadable, exited: 0),
            processes: processes,
            groups: groups,
            unattributedCPU: .known(max(0, busy - attributed))
        )
    }

    /// The row's processes added up, as a snapshot adds a group's: an app by its bundle, a lone process by its key.
    private static func group(of members: [ProcessUsage], in row: SampleApp) -> ProcessGroup {
        let id: ProcessGroupID = switch row.appBundle {
        case let bundle?: .app(bundle.path)
        case nil: .process(members.first?.key ?? last)
        }
        let sum = { (figure: (ProcessUsage) -> Observed<Double>) -> Observed<Double> in
            .known(members.reduce(0.0) { $0 + (value(of: figure($1)) ?? 0) })
        }
        return ProcessGroup(
            id: id,
            app: row.appBundle,
            processes: members.map(\.key),
            cpu: sum(\.cpu),
            memory: sum(\.memory),
            diskRead: sum(\.diskRead),
            diskWrite: sum(\.diskWrite),
            energy: sum(\.energy)
        )
    }

    /// The figure of an observation that is known.
    private static func value(of figure: Observed<Double>) -> Double? {
        if case let .known(value) = figure {
            return value
        }
        return nil
    }

    /// After every other key.
    private static let last = ProcessKey(pid: .max, startMicroseconds: .max)
}

extension ProcessKey {
    /// Whether this key comes before another: by pid, then by start time, as a snapshot orders its processes.
    func precedes(_ other: ProcessKey) -> Bool {
        pid != other.pid ? pid < other.pid : startMicroseconds < other.startMicroseconds
    }
}
