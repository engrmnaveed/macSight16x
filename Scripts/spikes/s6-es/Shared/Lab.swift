// SPDX-License-Identifier: Apache-2.0

/// The fixed process trees the lab tool makes, and what each should show.
enum LabTree: String, ReportEnum {
    /// One lab process forks 40 children that each live about 20 ms.
    case burst
    /// A chain of forks 40 deep.
    case chain
    /// A double fork in the manner of `nohup`: the grandchild outlives its parent and is taken over by the first
    /// process.
    case doubleFork
    /// A helper started through `open`, so that the first process starts it, not the lab.
    case openHelper

    static let ordered = allCases

    /// What one run of the tree should show, in the measure `LabRecord` gives it.
    var expected: UInt64 {
        switch self {
        case .burst: 40
        case .chain: 40
        case .doubleFork: 1
        case .openHelper: 1
        }
    }
}

/// The first process, which starts the rest and takes over orphans. **Verify**: `launchd(8)` says launchd runs "as the
/// first process"; that its number is 1 is the usual rule, not a sentence the page states.
enum FirstProcess {
    static let number: Int32 = 1
}

/// A lab tree's measure against what it should show.
struct LabTreeRecord: ReportRecord {
    var tree = LabTree.burst
    var expected: UInt64 = 0
    var seen: UInt64 = 0
}

/// The lab tool's processes, as the client saw them. A lab process is one running the lab's program (by its signing
/// identifier and our team), or a child forked by one before it starts another program.
struct LabCounts: ReportRecord {
    var labStarts: UInt64 = 0
    var labForks: UInt64 = 0
    var labEnds: UInt64 = 0
    /// Ends of lab processes the table held since their fork: each matches its fork.
    var labEndsMatchingFork: UInt64 = 0
    /// The most children one lab process forked (the burst's measure).
    var largestFamily: UInt64 = 0
    /// The most forks between a lab root and a descendant (the chain's measure).
    var deepestGeneration: UInt64 = 0
    /// Lab processes that ended with a parent other than the one that made them (the double fork's measure).
    var endedReparented: UInt64 = 0
    /// Lab programs started by the first process, which made them itself (the open helper's measure).
    var startedByFirstProcess: UInt64 = 0

    mutating func noteFork(parentChildren: UInt16, childDepth: UInt8) {
        labForks &+= 1
        largestFamily = max(largestFamily, UInt64(parentChildren))
        deepestGeneration = max(deepestGeneration, UInt64(max(childDepth, 1)) - 1)
    }

    mutating func noteLabStart(_ process: ProcessFacts) {
        labStarts &+= 1
        if process.parentNumber == FirstProcess.number, process.originalParentNumber == FirstProcess.number {
            startedByFirstProcess &+= 1
        }
    }

    mutating func noteLabEnd(_ process: ProcessFacts, fromFork: Bool) {
        labEnds &+= 1
        labEndsMatchingFork &+= fromFork ? 1 : 0
        endedReparented &+= process.parentNumber == process.originalParentNumber ? 0 : 1
    }

    /// Each tree's measure beside what it should show.
    var trees: [LabTreeRecord] {
        LabTree.ordered.map { tree in
            let seen = switch tree {
            case .burst: largestFamily
            case .chain: deepestGeneration
            case .doubleFork: endedReparented
            case .openHelper: startedByFirstProcess
            }
            return LabTreeRecord(tree: tree, expected: tree.expected, seen: seen)
        }
    }
}

/// The lab's counts and trees, as a report holds them.
struct LabRecord: ReportRecord {
    var counts = LabCounts()
    var trees: [LabTreeRecord] = []
}
