// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Groups processes by app or system location and adds up their figures.
enum ProcessGrouping {
    static func id(of process: ProcessCounters) -> ProcessGroupID {
        id(key: process.key, app: process.app, path: process.path)
    }

    static func id(key: ProcessKey, app: AppBundle?, path: Observed<ObservedString>) -> ProcessGroupID {
        if let app {
            return .app(app.path)
        }
        if key.pid > 0, case let .known(path) = path, ProcessLocation(path) == .service {
            return .macOS
        }
        return .process(key)
    }

    /// The groups of a pass's processes, ordered by their first member. `earlier` is the previous pass's processes
    /// when nothing came between the two passes, or `nil` when the rates of this pass are unknown anyway.
    static func groups(
        of processes: some Sequence<(ProcessUsage, ProcessGroupID)>,
        earlier: [ProcessCounters]?
    ) -> [ProcessGroup] {
        var members: [ProcessGroupID: [ProcessUsage]] = [:]
        var groupOf: [ProcessKey: ProcessGroupID] = [:]
        var order: [ProcessGroupID] = []
        for (process, group) in processes {
            if members[group] == nil {
                order.append(group)
            }
            members[group, default: []].append(process)
            groupOf[process.key] = group
        }
        // A group lost a member when a process in it at the previous pass is gone, or is now in another group
        // because it started another program.
        var incomplete = Set<ProcessGroupID>()
        for process in earlier ?? [] {
            let group = id(of: process)
            let current = groupOf[process.key]
            if current != group {
                incomplete.insert(group)
                // The process delta spans both locations. Neither row can claim that interval.
                if let current, group == .macOS || current == .macOS {
                    incomplete.insert(current)
                }
            }
        }
        return order.compactMap { group in
            guard let members = members[group], let first = members.first else { return nil }
            let isWhole = earlier != nil && !incomplete.contains(group)
            return ProcessGroup(
                id: group,
                app: first.app,
                processes: members.map(\.key),
                cpu: sum(members.map(\.cpu), isWhole: isWhole),
                memory: sum(members.map(\.memory), isWhole: true),
                diskRead: sum(members.map(\.diskRead), isWhole: isWhole),
                diskWrite: sum(members.map(\.diskWrite), isWhole: isWhole),
                energy: sum(members.map(\.energy), isWhole: isWhole)
            )
        }
    }

    /// The sum of the figures, or unknown when any is unknown or the group lost a member.
    private static func sum(_ figures: [Observed<Double>], isWhole: Bool) -> Observed<Double> {
        guard isWhole else { return .unknown(.notReported) }
        var total = 0.0
        for figure in figures {
            guard case let .known(value) = figure else { return .unknown(.notReported) }
            total += value
        }
        return .known(total)
    }
}
