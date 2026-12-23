// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI
import SightVitals

/// System's lists of the apps that use the most (B16), from one pass of the per-process sampler: the top three of each
/// panel and the table's top five by CPU (decision #33: each says whose processes it covers).
///
/// Apps are the snapshot's groups: an app bundle's processes, or one process outside any bundle. CPU is a share of the
/// whole Mac's, the cores a group used divided by the core count (as A7a), unknown while the core count is. Memory is
/// the footprint in bytes, disk the bytes read and written per second, power the CPU's energy in watts. A group whose
/// figure is not known yet, as on a process's first pass, is listed after those whose figure is, never as zero, so a
/// list is not empty while there are apps; the view puts it last and says it has no reading. The list itself is
/// unknown (`notCovered`) only when the pass could read no process at all.
///
/// The lists say "right now", so they carry when their pass began, and stand for now only while it is no older than
/// three of the per-process sampler's intervals while a list is shown (`shown(at:)`): after that, as when the sampler
/// has stopped or the page was out of sight, every list reads as not reported, as a stopped source's value does.
struct SystemProcessLists: Sendable, Equatable {
    /// How long a pass stands for now: three of the per-process sampler's intervals while a list is shown.
    static let maximumAge: TimeInterval = 3 * (SamplingRule.processes.whileWatched / .seconds(1))

    /// The CPU panel's top three.
    let cpu: Observed<SystemUserList>

    /// The memory panel's top three.
    let memory: Observed<SystemUserList>

    /// The disk panel's top three.
    let disk: Observed<SystemUserList>

    /// The battery panel's top three, by power.
    let power: Observed<SystemUserList>

    /// The table's top five by CPU, with their processes.
    let table: Observed<SystemTopUsers>

    /// When the pass they come from began, or `nil` before the first.
    let time: Date?

    /// Every list before the first pass, or from one too old to stand for now: not reported.
    static let notReadYet = SystemProcessLists(every: .notReported, time: nil)

    private init(
        cpu: Observed<SystemUserList>,
        memory: Observed<SystemUserList>,
        disk: Observed<SystemUserList>,
        power: Observed<SystemUserList>,
        table: Observed<SystemTopUsers>,
        time: Date?
    ) {
        self.cpu = cpu
        self.memory = memory
        self.disk = disk
        self.power = power
        self.table = table
        self.time = time
    }

    private init(every reason: UnknownReason, time: Date?) {
        self.init(
            cpu: .unknown(reason),
            memory: .unknown(reason),
            disk: .unknown(reason),
            power: .unknown(reason),
            table: .unknown(reason),
            time: time
        )
    }

    /// The lists from one pass, with the core count CPU is divided by.
    init(snapshot: ProcessSnapshot, cores: Observed<Int>) {
        guard snapshot.coverage.read > 0 || !snapshot.processes.isEmpty else {
            self.init(every: .notCovered, time: snapshot.time)
            return
        }
        let reading = SnapshotReading(snapshot: snapshot, cores: cores)
        self.init(
            cpu: .known(reading.list(.cpu, by: .cpu)),
            memory: .known(reading.list(.memory, by: .memory)),
            disk: .known(reading.list(.disk, by: .disk)),
            power: .known(reading.list(.power, by: .energy)),
            table: .known(reading.table()),
            time: snapshot.time
        )
    }

    /// The lists from the newest pass, CPU divided by the core count the provider's facts give; not read yet before the
    /// first pass.
    static func made(from snapshot: ProcessSnapshot?, provider: any VitalsProvider) async -> SystemProcessLists {
        guard let snapshot else { return .notReadYet }
        let cores: Observed<Int> = switch await provider.facts(CPUFacts.self) {
        case let .known(facts): facts.logicalCores
        case let .unknown(reason): .unknown(reason)
        }
        return SystemProcessLists(snapshot: snapshot, cores: cores)
    }

    /// The lists as an overview at a time shows them: these, while their pass is no older than `maximumAge` and not
    /// dated after now; otherwise every list not reported.
    func shown(at now: Date) -> SystemProcessLists {
        guard let time else { return self }
        let age = now.timeIntervalSince(time)
        return age >= 0 && age <= Self.maximumAge ? self : .notReadYet
    }
}

/// One snapshot read for System's lists.
private struct SnapshotReading {
    let snapshot: ProcessSnapshot
    let cores: Observed<Int>
    let processes: [ProcessKey: ProcessUsage]

    init(snapshot: ProcessSnapshot, cores: Observed<Int>) {
        self.snapshot = snapshot
        self.cores = cores
        processes = Dictionary(snapshot.processes.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// A panel's list: the groups with the largest known figures, then those with none, up to the list's length.
    func list(_ measure: SystemUserList.Measure, by figure: ProcessMeasure) -> SystemUserList {
        let rows = top(SystemUserList.maximumRows, by: figure).map { group in
            SystemPanelUser(id: id(of: group), name: name(of: group), figure: value(group.value(of: figure), figure))
        }
        return SystemUserList(measure: measure, rows: rows)
    }

    /// The table: the five groups with the most CPU, each with its processes, and how many more there are.
    func table() -> SystemTopUsers {
        let groups = top(SystemTopUsers.maximumRows, by: .cpu)
        let rows = groups.map { group in
            SystemTableRow(
                id: id(of: group),
                name: name(of: group),
                processCount: group.processes.count,
                cpu: share(group.cpu),
                memory: group.memory,
                power: group.energy,
                members: group.app == nil ? [] : members(of: group),
                moreMembers: 0
            )
        }
        return SystemTopUsers(
            rows: rows,
            moreApps: snapshot.groups.count - rows.count,
            scope: snapshot.scope == .allProcesses ? .allProcesses : .yourProcesses,
            notReadable: snapshot.coverage.notReadable
        )
    }

    /// The `count` groups with the largest known figure, then groups with no known figure in the snapshot's order.
    private func top(_ count: Int, by measure: ProcessMeasure) -> [ProcessGroup] {
        var groups = snapshot.topGroups(count, by: measure).entries
        guard groups.count < count else { return groups }
        let unranked = snapshot.groups.filter { group in
            guard case let .known(value) = group.value(of: measure) else { return true }
            return !value.isFinite
        }
        groups += unranked.prefix(count - groups.count)
        return groups
    }

    /// An app's processes, the most CPU first, those with no known figure last, ties by pid and start.
    private func members(of group: ProcessGroup) -> [SystemProcess] {
        group.processes.compactMap { processes[$0] }
            .sorted { first, second in
                switch (known(first.cpu), known(second.cpu)) {
                case let (one?, other?) where one != other: one > other
                case (.some, nil): true
                case (nil, .some): false
                default: (first.key.pid, first.key.startMicroseconds)
                    < (second.key.pid, second.key.startMicroseconds)
                }
            }
            .map { process in
                SystemProcess(
                    id: process.key,
                    name: process.name,
                    cpu: share(process.cpu),
                    memory: process.memory,
                    power: process.energy
                )
            }
    }

    private func id(of group: ProcessGroup) -> ProcessList.RowID {
        switch group.id {
        case let .app(path): .app(path)
        case let .process(key): .process(key)
        }
    }

    /// An app's folder name, or a lone process's name; unknown when the process was not read.
    private func name(of group: ProcessGroup) -> Observed<ObservedString> {
        if let app = group.app {
            return .known(app.name)
        }
        return group.processes.first.flatMap { processes[$0]?.name } ?? .unknown(.notReported)
    }

    /// A figure as a list shows it: CPU as a share of the Mac's, the others as measured.
    private func value(_ figure: Observed<Double>, _ measure: ProcessMeasure) -> Observed<Double> {
        measure == .cpu ? share(figure) : figure
    }

    /// Cores used as a share of the whole Mac's: unknown while the core count is, or when it is not above zero.
    private func share(_ cpu: Observed<Double>) -> Observed<Double> {
        switch (cpu, cores) {
        case let (.known(used), .known(count)) where count > 0: .known(used / Double(count))
        case let (.unknown(reason), _): .unknown(reason)
        case (.known, .unknown), (.known, .known): .unknown(.notReported)
        }
    }

    private func known(_ figure: Observed<Double>) -> Double? {
        guard case let .known(value) = figure, value.isFinite else { return nil }
        return value
    }
}
