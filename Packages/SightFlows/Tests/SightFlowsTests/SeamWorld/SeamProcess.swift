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
        case first, signature, program, exit
        /// What recognizes the agents changed, which is news of every process that runs.
        case change
    }

    /// Whose session it is in, from when on.
    struct Membership {
        /// What is learned late, such as a signature, was true from the start.
        let from: Double
        /// The session, `nil` for none; more than one where the world does not say which.
        let roots: Set<SeamRoot?>
        /// When the engine first had news of the process while it was in it, or `nil` for the time before it had. It
        /// works a process out when there is news of it, and once more when the signature of a program above it is
        /// read, as of the time of that news. So of one that was there before the program above it began it says until
        /// there is news of it that it is in no session, and that is final.
        let toldAt: Double?
        /// Whether that was learned only after the process had exited.
        var isAfterExit = false

        var isTold: Bool {
            toldAt != nil
        }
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
    /// When there was news of it.
    private var told: [(at: Double, news: News)] = []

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
    /// is in its parent's; and once in a session it stays there. What is learned later of a process above it moves it
    /// only as far as the engine had news of it by then (§4, "Members"), and one that has exited too.
    mutating func workOut(_ known: SeamKnowledge, under parent: SeamProcess?, at now: Double, _ news: News?) {
        guard isReported, let run = runs.last else { return }
        let news = isRunning || news == .exit ? news : nil
        if let news {
            told.append((now, news))
        }
        let above = parent?.session ?? Membership(from: started, roots: [nil], toldAt: started)
        if isRunning, !run.isRecognized, run.program.isAgent(isSigned: run.isSigned, known) {
            runs[runs.count - 1].isRecognized = true
            // Whether a session of the same agent that may be over takes it is not said here: it may be either.
            let same = (sessions.last?.roots ?? above.roots).filter { $0?.program.agent == run.program.agent }
            let roots = same.union([SeamRoot(process: key, program: run.program)])
            let from = news == .change ? now : run.from
            sessions.append(Membership(from: from, roots: roots, toldAt: from))
        } else if goesWith(above) {
            let since = max(started, above.from)
            let first = told.first { $0.at >= since }
            let from = first.map { Self.isFinal(before: $0.news) ? $0.at : since }
            if from != since {
                sessions.append(Membership(from: since, roots: above.roots, toldAt: nil))
            }
            if let first, let from {
                let isAfterExit = !isRunning && news == nil
                sessions.append(
                    Membership(from: from, roots: above.roots, toldAt: first.at, isAfterExit: isAfterExit)
                )
            }
        } else if let last = sessions.last, !last.isTold, let news {
            let from = Self.isFinal(before: news) ? now : last.from
            sessions.append(Membership(from: from, roots: last.roots, toldAt: now))
        }
    }

    /// Whether what was said of a process before this news of it was final: not if it was not reported yet, or if its
    /// own signature was missing.
    private static func isFinal(before news: News) -> Bool {
        switch news {
        case .first, .signature: false
        case .program, .exit, .change: true
        }
    }

    /// The session it is in now, from the time it truly came into it.
    private var session: Membership? {
        guard let last = sessions.last else { return nil }
        let first = sessions.lastIndex { $0.roots != last.roots }.map { $0 + 1 } ?? 0
        return Membership(from: min(sessions[first].from, last.from), roots: last.roots, toldAt: last.toldAt)
    }

    /// Whether it is in the session its parent is in now: it was in none, or the engine has not been asked about it
    /// since, or it came into the one it is in when its parent, as is known only now, was in this one already.
    private func goesWith(_ above: Membership) -> Bool {
        guard let last = sessions.last, last.roots != above.roots else { return sessions.isEmpty }
        guard last.roots != [nil], let mine = last.toldAt else { return true }
        return above.from <= mine && !last.roots.contains { $0?.process == key }
    }

    /// The sessions that a connection of it can truly be of; `nil` among them for none. There is more than one where
    /// it went from one into another after the connection opened.
    func roots(opened: Double) -> Set<SeamRoot?> {
        memberships(opened: opened).reduce(into: []) { $0.formUnion($1.roots) }
    }

    /// Whether the engine can know what a connection is of. What is learned only after its process has exited reaches
    /// it if the engine still holds that process, which one without room may not.
    func isTold(opened: Double, hasRoom: Bool) -> Bool {
        guard let held = memberships(opened: opened).first, held.isTold else { return false }
        return hasRoom || !held.isAfterExit
    }

    private func memberships(opened: Double) -> ArraySlice<Membership> {
        guard !sessions.isEmpty else { return [Membership(from: started, roots: [nil], toldAt: nil)] }
        return sessions[(sessions.lastIndex { $0.from <= opened } ?? 0)...]
    }
}
