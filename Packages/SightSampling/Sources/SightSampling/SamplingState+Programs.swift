// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

// The path of a program whose file is gone. The system gives none any more, so the stream keeps the one it reported
// while nothing read says that the process runs another program (`ProcessFacts.keepingPath(of:)`), and with it the
// signature that was read for that path. A process whose path was never read has none to keep.

extension SamplingState {
    /// What a look or a round read of a process, with the path the stream holds for it where the system no longer
    /// gives one and the program is the same.
    func keepingPath(_ read: ProcessFacts) -> ProcessFacts {
        // Nearly every read has its path: nothing is looked up for it.
        guard !read.executablePath.isKnown, let record = running[read.key] ?? waiting[read.key] else { return read }
        return read.keepingPath(of: facts(saying: record))
    }

    /// The facts a record says, with the identifier read beside its path.
    func facts(saying record: ObservedProcess) -> ProcessFacts {
        var facts = ProcessFacts(saying: record)
        facts.programIdentifier = programIdentifiers[record.key].map { .known($0) } ?? .unknown(.notReported)
        return facts
    }

    /// Notes the identifier read beside each path a look or a round has just put in a record, and forgets that of a
    /// record left without a path.
    mutating func noteProgramIdentifiers(_ read: [ProcessFacts]) {
        for facts in read where running[facts.key] != nil || waiting[facts.key] != nil {
            if facts.executablePath.isKnown, case let .known(identifier) = facts.programIdentifier {
                programIdentifiers[facts.key] = identifier
            } else {
                programIdentifiers[facts.key] = nil
            }
        }
    }
}
