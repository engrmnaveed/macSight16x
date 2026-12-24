// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightActorsSessions
import SightCore

/// What the session seam said of one process: who is behind it, and the records that answer rests on.
struct FlowAnswer: Sendable, Equatable {
    /// Nothing yet: the seam has not worked the process out, or does not hold it.
    static let notYet = FlowAnswer(answer: nil, records: [])

    /// The resolver's answer, or `nil` while there is none.
    let answer: ProcessAnswer?

    /// The process's record and then its parents', as far as they are held.
    let records: [ObservedProcess]

    /// Takes the seam's answer, read before the records and again after them. The two must agree, and the first record
    /// must be the process's own: otherwise news of it came in between, and it is asked about again.
    init(
        _ before: SessionAttribution,
        _ records: [ObservedProcess],
        _ after: SessionAttribution,
        of process: ProcessKey
    ) {
        guard before == after, case let .answered(answer) = after, answer.attribution.process == process,
              records.first?.key == process
        else {
            self = .notYet
            return
        }
        self.init(answer: answer, records: records)
    }

    private init(answer: ProcessAnswer?, records: [ObservedProcess]) {
        self.answer = answer
        self.records = records
    }

    /// Whether nothing on its way could still change the answer: there is one, and no signature that it rests on is
    /// still to be read. A signature decides whether a process is an agent, so for a session every process up to its
    /// root counts, and without one every process there is a record of. One that has exited is not read again, and one
    /// the provider cannot read ("not covered") never comes.
    ///
    /// A session's root counts though its record is not among these, as when a process between has exited: the program
    /// the answer gives for it says whether its signature is still to come. Of a program that is not known at all
    /// nothing is waited for here: it seldom comes, and an answer without it takes nothing back.
    ///
    /// The records do not reach every program that an answer rests on, as one more than 32 links up, or above a process
    /// that is no longer held. So the seam's own word is asked first (`ProcessAnswer.awaitsSignature`).
    var isFinal: Bool {
        guard let answer, !answer.awaitsSignature, !awaitsRootSignature else { return false }
        for record in records {
            if record.exit == nil, record.signing == .unknown(.notReported) {
                return false
            }
            if record.key == answer.attribution.session?.process {
                return true
            }
        }
        return true
    }

    /// Whether the signature of the program that the answer's session was recognized by may still be added to it: the
    /// program was found by its path, and nothing says that the root has exited or left that program.
    private var awaitsRootSignature: Bool {
        guard let session = answer?.attribution.session, let program = answer?.rootProgram, program.path.isKnown,
              program.signing == .unknown(.notReported)
        else { return false }
        guard let root = records.first(where: { $0.key == session.process }) else { return true }
        return root.exit == nil && root.executablePath == program.path
    }
}

extension FlowAnswer: RedactedPrinting {
    /// A fixed placeholder. Paths and names are never printed.
    static let placeholder = "<answer>"
}

/// Which processes are asked about, and when. Each is asked about once for all its connections.
struct FlowAsks: Sendable {
    private var due: [ProcessKey: Duration] = [:]

    /// The one being asked about now.
    private(set) var asking: ProcessKey?

    /// Whether none is to be asked about.
    var isEmpty: Bool {
        due.isEmpty
    }

    /// When the next one is due, or `nil` when there is none or one is being asked about.
    var nextDue: Duration? {
        asking == nil ? due.values.min() : nil
    }

    /// Asks about a process at a time, or sooner if it is due sooner.
    mutating func ask(_ process: ProcessKey, at time: Duration) {
        due[process] = min(due[process] ?? time, time)
    }

    /// Takes the process that has been due longest, if one is due: of those due at one moment, the one that started
    /// first.
    mutating func take(at elapsed: Duration) -> ProcessKey? {
        guard asking == nil else { return nil }
        let longest = due.min {
            ($0.value, $0.key.startMicroseconds, $0.key.pid) < ($1.value, $1.key.startMicroseconds, $1.key.pid)
        }
        guard let next = longest, next.value <= elapsed else { return nil }
        due[next.key] = nil
        asking = next.key
        return next.key
    }

    /// The answer came.
    mutating func finish() {
        asking = nil
    }

    /// Forgets everything but the one being asked about.
    mutating func clear() {
        due = [:]
    }
}
