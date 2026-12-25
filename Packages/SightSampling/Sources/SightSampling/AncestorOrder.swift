// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// Puts the process events of one look, one opening or one resync in the order the stream contract asks for.
///
/// No process's event comes before an event of one of its ancestors: an exec's `changed` before the children it
/// started, a parent's exit before its children's. The exit of a process comes before the report of a new process on
/// its pid. Apart from that the order given is kept, so the result does not depend on how the events were found.
public enum AncestorOrder {
    /// The events in that order. `parent` gives the parent a process names, through every record the caller keeps:
    /// running, exited or new in this look. Events that report no process keep their place at the front.
    ///
    /// A chain of parents is followed through processes with no event as far as `parent` knows it. A loop in bad
    /// records is followed once round; if two events must each come before the other, the rest keep the order given.
    public static func ordered(_ events: [ProcessEvent], parent: (ProcessKey) -> ProcessKey?) -> [ProcessEvent] {
        var front: [ProcessEvent] = []
        var nodes: [(event: ProcessEvent, key: ProcessKey)] = []
        for event in events {
            if let key = event.processKey {
                nodes.append((event, key))
            } else {
                front.append(event)
            }
        }
        var graph = Graph(count: nodes.count)
        let holders = Dictionary(nodes.indices.map { (nodes[$0].key, [$0]) }, uniquingKeysWith: +)
        var memo: [ProcessKey: ProcessKey?] = [:]
        for index in nodes.indices {
            if let ancestor = nearest(above: nodes[index].key, holders: holders, parent: parent, memo: &memo) {
                for from in holders[ancestor] ?? [] where from != index {
                    graph.add(from: from, to: index)
                }
            }
        }
        // On one pid, the exit of the process that held it before the report of the one that holds it now.
        var byPID: [Int32: [Int]] = [:]
        for index in nodes.indices {
            byPID[nodes[index].key.pid, default: []].append(index)
        }
        for indices in byPID.values where indices.count > 1 {
            for exit in indices where nodes[exit].event.isExit {
                for report in indices where nodes[report].key != nodes[exit].key && nodes[report].event.isAppeared {
                    graph.add(from: exit, to: report)
                }
            }
        }
        return front + graph.sorted().map { nodes[$0].event }
    }
}

private extension AncestorOrder {
    /// The nearest process above `key` that has an event, following `parent`. `memo` keeps, for each process with
    /// no event that a walk passed, the nearest process at or above it that has one, so each chain is walked once.
    static func nearest(
        above key: ProcessKey,
        holders: [ProcessKey: [Int]],
        parent: (ProcessKey) -> ProcessKey?,
        memo: inout [ProcessKey: ProcessKey?]
    ) -> ProcessKey? {
        var path: [ProcessKey] = []
        var visited: Set<ProcessKey> = [key]
        var next = parent(key)
        var found: ProcessKey?
        while let current = next {
            if holders[current] != nil {
                found = current
                break
            }
            if let known = memo[current] {
                found = known
                break
            }
            guard visited.insert(current).inserted else { break }
            path.append(current)
            next = parent(current)
        }
        for passed in path {
            memo[passed] = .some(found)
        }
        return found == key ? nil : found
    }

    /// Which events must come before which, sorted keeping the order given wherever the edges allow.
    struct Graph {
        var after: [[Int]]
        var before: [Int]

        init(count: Int) {
            after = Array(repeating: [], count: count)
            before = Array(repeating: 0, count: count)
        }

        mutating func add(from: Int, to: Int) {
            after[from].append(to)
            before[to] += 1
        }

        /// Kahn's sort, always taking the earliest ready event. What a loop holds back follows in the order given.
        func sorted() -> [Int] {
            var waiting = before
            var ready = MinimumHeap(waiting.indices.filter { waiting[$0] == 0 })
            var result: [Int] = []
            result.reserveCapacity(waiting.count)
            while let index = ready.pop() {
                result.append(index)
                for next in after[index] {
                    waiting[next] -= 1
                    if waiting[next] == 0 {
                        ready.push(next)
                    }
                }
            }
            if result.count < waiting.count {
                let placed = Set(result)
                result += waiting.indices.filter { !placed.contains($0) }
            }
            return result
        }
    }

    /// A small binary heap of indices, smallest first.
    struct MinimumHeap {
        var items: [Int] = []

        init(_ initial: [Int]) {
            for item in initial {
                push(item)
            }
        }

        mutating func push(_ item: Int) {
            items.append(item)
            var child = items.count - 1
            while child > 0 {
                let parent = (child - 1) / 2
                guard items[child] < items[parent] else { break }
                items.swapAt(child, parent)
                child = parent
            }
        }

        mutating func pop() -> Int? {
            guard let first = items.first else { return nil }
            let last = items.removeLast()
            if !items.isEmpty {
                items[0] = last
                var parent = 0
                while true {
                    let left = 2 * parent + 1
                    let right = left + 1
                    var smallest = parent
                    if left < items.count, items[left] < items[smallest] {
                        smallest = left
                    }
                    if right < items.count, items[right] < items[smallest] {
                        smallest = right
                    }
                    guard smallest != parent else { break }
                    items.swapAt(parent, smallest)
                    parent = smallest
                }
            }
            return first
        }
    }
}

extension ProcessEvent {
    /// The process the event reports, or `nil` for a gap or a marker.
    var processKey: ProcessKey? {
        switch self {
        case let .appeared(process), let .changed(process), let .exited(process): process.key
        case .gap, .resynchronized, .firstPassEnded: nil
        }
    }

    var isExit: Bool {
        if case .exited = self {
            true
        } else {
            false
        }
    }

    var isAppeared: Bool {
        if case .appeared = self {
            true
        } else {
            false
        }
    }
}
