// SPDX-License-Identifier: Apache-2.0

extension ProcessLister {
    /// A process found, before anything is read about it.
    struct Node {
        var role: ProcessRole
        var parent: Int32?
        /// When it was found, so that the order of the report does not depend on dictionary order.
        let order: Int
        var descendantsNotRead: ReadFailure?
    }

    /// The processes found so far, by id.
    struct Work {
        var nodes: [Int32: Node] = [:]
        /// False once a limit has kept something out.
        var isComplete = true
        let limit: Int

        init(limit: Int) {
            self.limit = limit
        }

        /// Adds a process, or refuses and marks the work incomplete when it is full.
        @discardableResult
        mutating func add(_ pid: Int32, role: ProcessRole, parent: Int32?) -> Bool {
            guard nodes.count < limit else {
                isComplete = false
                return false
            }
            nodes[pid] = Node(role: role, parent: parent, order: nodes.count, descendantsNotRead: nil)
            return true
        }

        /// Every id, a parent before everything below it and the children of one parent by id. Processes whose
        /// parent is not here come in the order they were found. A loop in the parent links, which no real
        /// system should produce, is cut and its processes come last, so that none is lost.
        func treeOrder() -> [Int32] {
            var children: [Int32: [Int32]] = [:]
            var tops: [(pid: Int32, order: Int)] = []
            for (pid, node) in nodes {
                if let parent = node.parent, nodes[parent] != nil {
                    children[parent, default: []].append(pid)
                } else {
                    tops.append((pid, node.order))
                }
            }
            for parent in Array(children.keys) {
                children[parent]?.sort()
            }
            var result: [Int32] = []
            var visited: Set<Int32> = []
            func walk(from top: Int32) {
                var stack = [top]
                while let pid = stack.popLast() {
                    guard visited.insert(pid).inserted else {
                        continue
                    }
                    result.append(pid)
                    stack.append(contentsOf: (children[pid] ?? []).reversed())
                }
            }
            for top in tops.sorted(by: { $0.order < $1.order }) {
                walk(from: top.pid)
            }
            let leftovers = nodes.filter { !visited.contains($0.key) }.sorted { $0.value.order < $1.value.order }
            for (pid, _) in leftovers {
                walk(from: pid)
            }
            return result
        }
    }
}
