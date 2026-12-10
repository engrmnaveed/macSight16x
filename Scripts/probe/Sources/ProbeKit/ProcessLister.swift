// SPDX-License-Identifier: Apache-2.0

/// Finds the processes a run is about, and reads each one.
///
/// It looks only at what it is pointed at: the processes named, everything below them, and with
/// `includesAncestors` the chain above each one up to `launchd`. It never lists the other processes on
/// the Mac: a process in the chain above is not expanded, so its other children are not listed.
public struct ProcessLister: Sendable {
    /// The process id of `launchd`. It is never named as a starting point, since nearly everything is below it.
    static let launchd: Int32 = 1

    private let source: any ProcessSource
    private let includesAncestors: Bool
    private let processLimit: Int
    private let linkLimit: Int

    /// Makes a lister over a source of facts.
    public init(
        source: any ProcessSource,
        includesAncestors: Bool,
        processLimit: Int = Limits.processes,
        linksAbove: Int = Limits.linksAbove
    ) {
        self.source = source
        self.includesAncestors = includesAncestors
        self.processLimit = processLimit
        linkLimit = linksAbove
    }

    /// Lists the processes with these ids, what is below them and, if asked, what is above them. Ids of
    /// `launchd` and below are ignored, and an id given twice counts once.
    public func list(pointedAt pids: [Int32]) -> Listing {
        var work = Work(limit: processLimit)
        let roots = Self.distinctStartingPoints(pids)
        for pid in roots {
            work.add(pid, role: .pointedAt, parent: parent(of: pid))
        }
        if includesAncestors {
            for pid in roots {
                addAncestors(of: pid, to: &work)
            }
        }
        addDescendants(of: roots, to: &work)
        return read(work)
    }

    private static func distinctStartingPoints(_ pids: [Int32]) -> [Int32] {
        var seen: Set<Int32> = []
        return pids.filter { $0 > launchd && seen.insert($0).inserted }
    }

    private func parent(of pid: Int32) -> Int32? {
        guard case let .read(parent) = source.parentID(of: pid), parent > 0, parent != pid else {
            return nil
        }
        return parent
    }

    /// Adds the chain above a process that is already in the work, outermost last, stopping at `launchd`,
    /// at a process already there, where the system will not say, or after `linkLimit` links.
    private func addAncestors(of pid: Int32, to work: inout Work) {
        var current = pid
        var links = 0
        while let above = work.nodes[current]?.parent, work.nodes[above] == nil {
            guard links < linkLimit else {
                work.isComplete = false
                return
            }
            let beyond = above == Self.launchd ? nil : parent(of: above)
            guard work.add(above, role: .ancestor, parent: beyond) else {
                return
            }
            links += 1
            current = above
        }
    }

    /// Adds everything below the starting points, nearest first.
    private func addDescendants(of roots: [Int32], to work: inout Work) {
        var queue = roots
        var head = 0
        while head < queue.count {
            let pid = queue[head]
            head += 1
            switch source.childIDs(of: pid) {
            case let .notRead(failure):
                work.nodes[pid]?.descendantsNotRead = failure
            case let .read(children):
                let candidates = Set(children).filter { $0 > Self.launchd && $0 != pid }.sorted()
                guard adopt(candidates, below: pid, queue: &queue, work: &work) else {
                    return
                }
            }
        }
    }

    /// Adds the children not yet in the work and queues them. Returns false when the limit stopped it.
    private func adopt(_ children: [Int32], below pid: Int32, queue: inout [Int32], work: inout Work) -> Bool {
        for child in children {
            if let existing = work.nodes[child] {
                // A process met above one starting point and below another is below a starting point.
                if existing.role == .ancestor {
                    work.nodes[child]?.role = .descendant
                    queue.append(child)
                }
                continue
            }
            guard work.add(child, role: .descendant, parent: pid) else {
                return false
            }
            queue.append(child)
        }
        return true
    }

    /// Puts the nodes in tree order, then reads the path and signature of each.
    private func read(_ work: Work) -> Listing {
        let order = work.treeOrder()
        var indexes: [Int32: Int] = [:]
        for (position, pid) in order.enumerated() {
            indexes[pid] = position + 1
        }
        var processes: [ListedProcess] = []
        var notFound = 0
        for pid in order {
            guard let node = work.nodes[pid] else {
                continue
            }
            let path = source.executablePath(of: pid)
            if node.role == .pointedAt, path.failure == .noSuchProcess {
                notFound += 1
            }
            processes.append(ListedProcess(
                index: processes.count + 1,
                parentIndex: node.parent.flatMap { indexes[$0] },
                role: node.role,
                path: path,
                signing: source.signing(of: pid),
                descendantsNotRead: node.descendantsNotRead
            ))
        }
        return Listing(processes: processes, isComplete: work.isComplete, pointedAtNotFound: notFound)
    }
}
