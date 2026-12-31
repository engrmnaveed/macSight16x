// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals

/// Per-process snapshots for the lists' tests.
enum SystemSnapshots {
    static func key(_ pid: Int32) -> ProcessKey {
        ProcessKey(pid: pid, startMicroseconds: 1_796_000_000_000_000 + Int64(pid))
    }

    static func app(_ name: String) -> AppBundle {
        AppBundle(path: ObservedString("/Applications/\(name).app"), name: ObservedString(name))
    }

    static func process(
        _ pid: Int32,
        _ name: String,
        app: AppBundle?,
        cpu: Observed<Double>,
        path: String? = nil,
        memory: Double = 100_000_000,
        disk: Double = 1000,
        energy: Observed<Double> = .known(0.5)
    ) -> ProcessUsage {
        ProcessUsage(
            key: key(pid),
            name: .known(ObservedString(name)),
            path: .known(ObservedString(path ?? app
                    .map { "\($0.path.untrusted)/Contents/MacOS/\(name)" } ?? "/usr/bin/\(name)")),
            app: app,
            cpu: cpu,
            memory: .known(memory),
            diskRead: .known(disk),
            diskWrite: .known(disk),
            energy: energy
        )
    }

    /// A complete interval with the same grouping as a live pass.
    static func grouped(_ processes: [ProcessUsage]) -> ProcessSnapshot {
        ProcessSnapshot(
            time: History.base,
            scope: .sameUser,
            coverage: ProcessCoverage(read: processes.count, notReadable: 214, exited: 0),
            processes: processes,
            groups: ProcessGroup.groups(forCompleteInterval: processes),
            unattributedCPU: .known(0.75)
        )
    }

    /// A group of processes, their figures added up as the sampler adds them; unknown when any member's is.
    static func group(_ members: [ProcessUsage]) -> ProcessGroup {
        func sum(_ figure: (ProcessUsage) -> Observed<Double>) -> Observed<Double> {
            var total = 0.0
            for member in members {
                guard case let .known(value) = figure(member) else { return .unknown(.notReported) }
                total += value
            }
            return .known(total)
        }
        let app = members.first?.app
        return ProcessGroup(
            id: app.map { .app($0.path) } ?? .process(members[0].key),
            app: app,
            processes: members.map(\.key),
            cpu: sum(\.cpu),
            memory: sum(\.memory),
            diskRead: sum(\.diskRead),
            diskWrite: sum(\.diskWrite),
            energy: sum(\.energy)
        )
    }

    /// A pass that read every process given, grouped as given, with some processes it could not read.
    static func snapshot(
        _ groups: [[ProcessUsage]],
        notReadable: Int = 214,
        at time: Date = History.base
    ) -> ProcessSnapshot {
        let processes = groups.flatMap(\.self).sorted { ($0.key.pid, $0.key.startMicroseconds) < (
            $1.key.pid,
            $1.key.startMicroseconds
        ) }
        return ProcessSnapshot(
            time: time,
            scope: .sameUser,
            coverage: ProcessCoverage(read: processes.count, notReadable: notReadable, exited: 0),
            processes: processes,
            groups: groups.map(group),
            unattributedCPU: .unknown(.notReported)
        )
    }

    /// The copy guide's apps: Claude Code, Xcode with six processes, Cursor, Slack and Safari, and a lone `git`.
    static var calm: ProcessSnapshot {
        calmPass(at: History.base)
    }

    /// The copy guide's apps in a pass that began at a time.
    static func calmPass(at time: Date) -> ProcessSnapshot {
        let claude = app("Claude Code")
        let xcode = app("Xcode")
        return snapshot([
            [
                process(47102, "node", app: claude, cpu: .known(0.73), memory: 820_000_000, energy: .known(1.6)),
                process(47388, "node", app: claude, cpu: .known(0.35), memory: 310_000_000, energy: .known(0.8)),
            ],
            (0 ..< 6).map { index in
                process(700 + Int32(index), "Xcode \(index)", app: xcode, cpu: .known(0.1 * Double(index)))
            },
            [process(900, "Cursor", app: app("Cursor"), cpu: .known(0.48), memory: 1_200_000_000)],
            [process(910, "Slack", app: app("Slack"), cpu: .known(0.12))],
            [process(920, "Safari", app: app("Safari"), cpu: .known(0.06), disk: 3_000_000)],
            [process(47240, "git", app: nil, cpu: .known(0.084))],
        ], at: time)
    }
}
