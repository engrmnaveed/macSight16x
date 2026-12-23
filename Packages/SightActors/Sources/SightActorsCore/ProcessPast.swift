// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What a table saw of a process that the process's record no longer says: the programs it ran before the one it runs
/// now, as far as the table keeps them.
///
/// A registry file is asked about the program a record gives. A program the process replaced is asked about only
/// through this, after a change of file (docs/engineering/actors-and-agents.md §2, "An answer of no session has a rule
/// of its own").
public struct ProcessPast: Sendable, Equatable {
    /// The most programs kept for one process.
    public static let programLimit = 4

    /// The past of a process that was only ever seen as its record says.
    public static let nothingLeft = ProcessPast(isWhole: true)

    /// The past of a process of which nothing is kept, so that it may have been anything.
    public static let notKept = ProcessPast(isWhole: false)

    /// The different programs the process left, the first one first.
    public private(set) var programs: [LeftProgram] = []

    /// Whether there was nothing else: the process left no more different programs than are kept, and never had another
    /// parent.
    public private(set) var isWhole: Bool

    private init(isWhole: Bool) {
        self.isWhole = isWhole
    }

    /// Notes what a record says that the next one of the same process does not.
    mutating func note(_ record: ObservedProcess, replacedBy next: ObservedProcess) {
        if case .known = record.parent, record.parent != next.parent {
            // What lay above it then is not what a walk finds now.
            isWhole = false
        }
        let program = LeftProgram(of: record)
        guard program.isLeft(by: next), !programs.contains(program) else { return }
        guard programs.count < Self.programLimit else {
            isWhole = false
            return
        }
        programs.append(program)
    }
}

/// A program a process ran and then replaced: the two facts of its record a recognizer reads, and nothing else.
///
/// Two are equal only byte for byte. Swift's `==` takes canonically equivalent text as equal, which could be two files.
public struct LeftProgram: Sendable, Equatable {
    /// The path of the program. Untrusted.
    public let executablePath: Observed<ObservedString>

    /// Who signed it.
    public let signing: Observed<SigningIdentity>

    /// The program a record gives.
    init(of record: ObservedProcess) {
        executablePath = record.executablePath
        signing = record.signing
    }

    /// The record the process has now, with this program in place of its own.
    func record(in current: ObservedProcess) -> ObservedProcess {
        var earlier = current
        earlier.executablePath = executablePath
        earlier.signing = signing
        return earlier
    }

    /// Whether the next record of the process gives another program: a known path or a known signature is no longer the
    /// same. One that only became known, as a signature read a moment after the start, tells more of the same program.
    func isLeft(by next: ObservedProcess) -> Bool {
        let next = Self(of: next)
        return executablePath.isKnown && !hasPath(of: next) || signing.isKnown && !hasSigning(of: next)
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.hasPath(of: rhs) && lhs.hasSigning(of: rhs)
    }

    private func hasPath(of other: Self) -> Bool {
        switch (executablePath, other.executablePath) {
        case let (.known(path), .known(others)): Self.haveSameBytes(path, others)
        default: executablePath == other.executablePath
        }
    }

    private func hasSigning(of other: Self) -> Bool {
        guard signing == other.signing else { return false }
        guard case let (.known(mine), .known(others)) = (signing, other.signing) else { return true }
        return Self.haveSameBytes(mine.signingIdentifier, others.signingIdentifier)
            && Self.haveSameBytes(mine.teamIdentifier, others.teamIdentifier)
    }

    private static func haveSameBytes(_ lhs: ObservedString?, _ rhs: ObservedString?) -> Bool {
        guard let lhs, let rhs else { return lhs == nil && rhs == nil }
        return lhs.untrusted.utf8.elementsEqual(rhs.untrusted.utf8)
    }
}
