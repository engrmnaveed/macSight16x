// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import SightNet
import Testing

extension FlowAnswer {
    /// What the pipeline would be told of a process, read as it reads it: the seam's answer, the records it rests on,
    /// and nothing in between.
    init(of process: ProcessKey, from seam: SessionSeam<ToldRecognizer>) {
        let answer = seam.attribution(of: process)
        self.init(answer, seam.records(along: process), answer, of: process)
    }
}

/// What a world with a real session seam is held to. Whose session a connection is of, and whether that is a browser's,
/// is worked out from the world's own truth.
extension SeamWorld {
    private func roots(of flow: Flow) -> Set<SeamRoot?> {
        processes[flow.process]?.roots(opened: flow.opened) ?? [nil]
    }

    /// Whether a connection is certainly of a session whose own program is a browser by this list.
    private func isBrowsers(_ flow: Flow, by list: SeamList) -> Bool {
        roots(of: flow).allSatisfy { $0?.program.isBrowser(by: list) == true }
    }

    /// Whether a session is certainly a browser's by a list: every program its root ran as that agent is one.
    private func isBrowsers(_ session: SessionRoot, by list: SeamList) -> Bool {
        let ran = processes[session.process]?.runs.filter { $0.isRecognized && $0.program.agentKey == session.agent }
        return ran?.isEmpty == false && ran?.allSatisfy { $0.program.isBrowser(by: list) } == true
    }

    /// Whether the pipeline was told, by an answer that has the signature of its root, that a process is in a session
    /// that is a browser's by the list in use then and by this one.
    private func isToldBrowsers(_ told: (answer: FlowAnswer, browsers: BrowserList)?, by list: SeamList) -> Bool {
        guard let told, let answer = told.answer.answer, let session = answer.attribution.session,
              answer.rootProgram?.signing.isKnown == true, let then = lists[told.browsers]
        else { return false }
        return isBrowsers(session, by: then) && isBrowsers(session, by: list)
    }

    /// Whether a row or a first record names a session that is a browser's, with the signature that says so.
    private func namesBrowsers(_ attribution: FlowAttribution, by list: SeamList) -> Bool {
        guard let session = attribution.session, attribution.rootProgram?.signing.value != nil else { return false }
        return isBrowsers(session, by: list)
    }

    /// Whether a first record has its last answer, and that names a session the connection truly opened in and that is
    /// no browser's. Its process may have gone on into a browser's session since, which says nothing of it.
    private func isOthers(_ opening: FlowOpening, _ flow: Flow, by list: SeamList) -> Bool {
        !opening.attribution.joinFlags.contains(.provisional) && roots(of: flow).contains { root in
            root.map { $0.process == opening.attribution.session?.process && !$0.program.isBrowser(by: list) } ?? false
        }
    }

    // MARK: - On the way

    /// From the moment the pipeline was told that a process is in a browser's session, no first record says where it
    /// connects, and none that names such a session ever does. Before that one may, on an answer that is provisional.
    mutating func checkBatches() {
        for place in checkedBatches ..< bench.sink.batches.count {
            guard let list = bench.sink.browsersOfBatches[place].flatMap({ lists[$0] }) else {
                Issue.record("seed \(seed): a list that nobody made is in use")
                continue
            }
            for case let .opened(opening) in bench.sink.batches[place].changes where !opening.facts.isFarEndNotKept {
                guard let flow = flows[opening.facts.connection] else { continue }
                let isTold = isToldBrowsers(bench.answersOfBatches[place][flow.process], by: list)
                if namesBrowsers(opening.attribution, by: list) || (isTold && !isOthers(opening, flow, by: list)) {
                    Issue.record("handed over: \(story(of: opening.facts.connection))")
                }
                storedBeforeKnown += isBrowsers(flow, by: list) ? 1 : 0
            }
        }
        checkedBatches = bench.sink.batches.count
    }

    // MARK: - At its end

    /// What the store has of the connections, by what they truly were.
    struct Stored {
        /// Those of browsers' sessions.
        var browsers = 0
        /// Those that have a far end though their own row names a browser's session.
        var kept: [ConnectionID] = []
        /// Those of browsers' sessions that have one and whose row names no such session: the seam had let go of what
        /// would say so.
        var lost: [ConnectionID] = []
        /// Those that have one because the engine was not told whose their process is (`SeamProcess.Membership`).
        var untold: [ConnectionID] = []
        /// Those that have one because only a later list says that their session is a browser's (`wasKeptWhenOver`).
        var keptWhenOver: [ConnectionID] = []
        /// Those of sessions that are certainly no browser's, and those of them that have no far end.
        var honest = 0
        var honestNotKept: [ConnectionID] = []
        /// Those of them that have none though all that says whose they are was known in time.
        var honestLost: [ConnectionID] = []
    }

    func stored() -> Stored {
        var stored = Stored()
        let longest = SeamList(hasAddedApp: true, isSecondRegistry: true)
        for (id, row) in bench.sink.rows {
            guard let flow = flows[id] else { continue }
            let isKept = !row.facts.isFarEndNotKept
            if isKept, namesBrowsers(row.attribution, by: list) {
                stored.kept.append(id)
            }
            if isBrowsers(flow, by: list) {
                stored.browsers += 1
                if isKept, processes[flow.process]?.isTold(opened: flow.opened, hasRoom: hasRoom) == false {
                    stored.untold.append(id)
                } else if isKept, wasKeptWhenOver(flow, row.attribution) {
                    stored.keptWhenOver.append(id)
                } else if isKept {
                    stored.lost.append(id)
                }
            } else if roots(of: flow).allSatisfy({ $0?.program.isBrowser(by: longest) == false }) {
                stored.honest += 1
                if !isKept {
                    stored.honestNotKept.append(id)
                    // Outside a session a second program cannot keep its place by the first one's row.
                    let replaced = row.attribution.session == nil && (processes[flow.process]?.runs.count ?? 0) > 1
                        && bench.sink.processes[flow.process]?.covers(row.attribution.program) == false
                    if isKnownInTime(flow), !replaced {
                        stored.honestLost.append(id)
                    }
                }
            }
        }
        return stored
    }

    /// Whether a connection was over when the final answer about its process came, and that named a session that was no
    /// browser's by the list in use then. It kept its far end, and one that is over is not revised for its session
    /// alone. So its row still names what the answer before did, and no later list finds it by its session.
    private func wasKeptWhenOver(_ flow: Flow, _ row: FlowAttribution) -> Bool {
        guard flow.isOver, row.joinFlags.contains(.provisional) else { return false }
        return bench.answersOfBatches.contains { told in
            guard let told = told[flow.process], told.answer.isFinal, let then = lists[told.browsers],
                  let session = told.answer.answer?.attribution.session, session != row.session
            else { return false }
            return !isBrowsers(session, by: then)
        }
    }

    /// Whether the row of a connection that was lost names a session, which is another one than its own: what an engine
    /// that let go of too much can answer without a word of doubt.
    func namesAnotherSession(_ id: ConnectionID) -> Bool {
        bench.sink.rows[id]?.attribution.session != nil
    }

    /// Whether all that says whose a connection is was known when it opened: its process and every one above it were
    /// reported, and the signature of all they ran was read while they ran it. What is read later may come too late:
    /// an answer that names a browser counts though it is not the last one.
    private func isKnownInTime(_ flow: Flow) -> Bool {
        var next: ProcessKey? = flow.process
        while let key = next {
            guard let process = processes[key], process.reportedAt <= flow.opened,
                  process.runs.allSatisfy({ $0.isSigned && ($0.signedAt ?? .infinity) <= flow.opened })
            else { return false }
            next = process.parent
        }
        return true
    }

    // MARK: - For a test's message

    /// A connection and what was said and is true of it. Everything in it is invented.
    func story(of id: ConnectionID) -> String {
        guard let flow = flows[id] else { return "?" }
        func text(_ session: SessionRoot?) -> String {
            session.map { "\($0.process.pid) \($0.agent.rawValue)" } ?? "none"
        }
        let told = bench.answers[flow.process]?.answer
        let row = bench.sink.rows[id]?.attribution
        var lines = [
            "seed \(seed): opened \(flow.opened), over \(flow.isOver), at \(bench.now), \(changes) changes",
            "roots \(roots(of: flow).map { $0.map { "\($0.process.pid) \($0.program)" } ?? "none" })",
            "told \(text(told?.answer?.attribution.session)), final \(told?.isFinal ?? false)",
            "row \(text(row?.session)) flags \(row?.joinFlags.rawValue ?? 0)",
        ]
        var next: ProcessKey? = flow.process
        while let key = next, let process = processes[key] {
            lines.append("\(key.pid) \(process.story)")
            next = process.parent
        }
        return lines.joined(separator: "\n    ")
    }
}

extension SeamProcess {
    /// What it ran and whose session it was in, for a test's message.
    var story: String {
        let runs = runs.map { "\($0.program)@\($0.from) signed \($0.signedAt ?? .infinity)" }
        let sessions = sessions.map { held in
            let roots = held.roots.map { $0.map { "\($0.process.pid)" } ?? "none" }.joined(separator: " or ")
            return "\(held.from): \(roots)\(held.isTold ? "" : " untold")"
        }
        let exit = record.exit.map { "\($0.time.timeIntervalSince(CoreBench.streamTime(0)))" } ?? "none"
        return "seen \(reportedAt) \(runs) in \(sessions) exit \(exit)"
    }
}
