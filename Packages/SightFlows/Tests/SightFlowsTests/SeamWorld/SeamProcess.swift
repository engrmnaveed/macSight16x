// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightFlows

/// A session as it truly is: the process that started it, and the program that process ran then.
struct SeamRoot: Hashable {
    let process: ProcessKey
    let program: SeamProgram
}

/// A process of a world that has a real session seam, as it truly is, with the record the provider gives of it. Times
/// are in seconds of the pipeline's clock.
struct SeamProcess {
    /// A program it ran, from when on.
    struct Run {
        let program: SeamProgram
        let from: Double
        /// When its signature is read, if the process still runs it then; `nil` when it never is.
        let signedAt: Double?
        var isSigned = false
        /// Whether it was an agent by all that was known at some moment while it ran.
        var isRecognized = false
    }

    /// What a look can bring of a process.
    enum News {
        case first, signature, program
        /// What recognizes the agents changed, which is news of every process.
        case change
    }

    /// Whose session it is in, from when on.
    struct Membership {
        /// What is learned late, such as a signature, was true from the start.
        let from: Double
        /// The session, `nil` for none; more than one where the world does not say which.
        let roots: Set<SeamRoot?>
        /// Whether the engine is told. It works a process out when there is news of that process, and not when only the
        /// signature of one above it is read. Until then it says of such a process that it is in no session.
        let isTold: Bool
    }

    let key: ProcessKey
    let parent: ProcessKey?
    let started: Double
    /// When the provider first reports it, which may be after its first connection.
    let reportedAt: Double
    private(set) var runs: [Run]
    private(set) var record: ObservedProcess
    private(set) var isReported = false
    /// The sessions it was in, one after the other.
    private(set) var sessions: [Membership] = []

    init(
        pid: Int32,
        _ program: SeamProgram,
        in parent: ProcessKey?,
        at now: Double,
        reported: Double,
        signed: Double?
    ) {
        let start = CoreBench.streamTime(now)
        key = ProcessKey(pid: pid, startMicroseconds: Int64(start.timeIntervalSince1970 * 1_000_000) + Int64(pid))
        self.parent = parent
        started = now
        reportedAt = reported
        runs = [Run(program: program, from: now, signedAt: signed)]
        record = ObservedProcess(
            key: key,
            source: .sampling,
            parent: .known(parent ?? Self.launchd),
            ownerUserID: .known(501),
            executablePath: .known(ObservedString(program.path)),
            name: .unknown(.notReported),
            signing: .unknown(.notReported),
            workingDirectory: .unknown(.notReported),
            responsible: .unknown(.notCovered),
            firstSeen: start,
            lastSeen: start,
            exit: nil
        )
    }

    static let launchd = ProcessKey(pid: 1, startMicroseconds: 1_795_000_000_000_000)

    var isRunning: Bool {
        record.exit == nil
    }

    // MARK: - What the provider sees

    /// The provider looks: the record it has from then on. Gives whether it read the signature.
    private mutating func seen(at now: Double) -> Bool {
        record.lastSeen = CoreBench.streamTime(now)
        guard let run = runs.last, !run.isSigned, let signedAt = run.signedAt, signedAt <= now else { return false }
        runs[runs.count - 1].isSigned = true
        record.signing = .known(run.program.signing)
        return true
    }

    /// What a look finds of it: its first record, or its signature.
    mutating func look(at now: Double) -> (event: ProcessEvent, news: News)? {
        guard isRunning, isReported || reportedAt <= now else { return nil }
        let isRead = seen(at: now)
        guard isReported else {
            isReported = true
            record.firstSeen = record.lastSeen
            return (.appeared(record), .first)
        }
        return isRead ? (.changed(record), .signature) : nil
    }

    /// It runs another program in its place, which the same look sees.
    mutating func exec(_ program: SeamProgram, at now: Double, signed: Double?) -> (event: ProcessEvent, news: News) {
        runs.append(Run(program: program, from: now, signedAt: signed))
        record.executablePath = .known(ObservedString(program.path))
        record.signing = .unknown(.notReported)
        _ = seen(at: now)
        return (.changed(record), .program)
    }

    mutating func exit(at now: Double) -> ProcessEvent {
        record.exit = ProcessExit(time: CoreBench.streamTime(now), isExact: false)
        return .exited(record)
    }

    /// A resync restates it as it stands.
    mutating func restated(at now: Double) -> (event: ProcessEvent, news: News?) {
        let isRead = seen(at: now)
        return (.appeared(record), isRead ? .signature : nil)
    }

    // MARK: - The truth

    /// Works out whose session it is in now, after the one that started it. This is the rule of actors-and-agents §2,
    /// step 3, said plainly: a process that runs an agent starts a session, or stays in one of that agent; any other
    /// is in its parent's; and once in a session it stays there, whatever is learned later of a process above it.
    mutating func workOut(_ known: SeamKnowledge, under parent: SeamProcess?, at now: Double, _ news: News?) {
        guard isReported, isRunning, let run = runs.last else { return }
        let above = parent?.sessions.last ?? Membership(from: started, roots: [nil], isTold: true)
        if !run.isRecognized, run.program.isAgent(isSigned: run.isSigned, known) {
            runs[runs.count - 1].isRecognized = true
            // Whether a session of the same agent that may be over takes it is not said here: it may be either.
            let same = (sessions.last?.roots ?? above.roots).filter { $0?.program.agent == run.program.agent }
            let roots = same.union([SeamRoot(process: key, program: run.program)])
            sessions.append(Membership(from: news == .change ? now : run.from, roots: roots, isTold: true))
        } else if sessions.isEmpty || sessions.last?.roots == [nil] && above.roots != [nil] {
            sessions.append(Membership(from: max(started, above.from), roots: above.roots, isTold: news != nil))
        } else if let last = sessions.last, !last.isTold, let news {
            // What it was told before that was final, unless its own signature was missing.
            sessions.append(Membership(
                from: news == .signature ? last.from : now, roots: last.roots, isTold: true
            ))
        }
    }

    /// The sessions that a connection of it can truly be of; `nil` among them for none. There is more than one where
    /// it went from one into another after the connection opened.
    func roots(opened: Double) -> Set<SeamRoot?> {
        memberships(opened: opened).reduce(into: []) { $0.formUnion($1.roots) }
    }

    /// Whether the engine can know what a connection is of.
    func isTold(opened: Double) -> Bool {
        memberships(opened: opened).first?.isTold ?? false
    }

    private func memberships(opened: Double) -> ArraySlice<Membership> {
        guard !sessions.isEmpty else { return [Membership(from: started, roots: [nil], isTold: false)] }
        return sessions[(sessions.lastIndex { $0.from <= opened } ?? 0)...]
    }
}
