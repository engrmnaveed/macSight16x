// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet

/// What was handed over already, put right by a later answer.
///
/// The rule for a browser's far end: from the moment an answer names a browser, nothing of its process that waits to be
/// written says where it goes. What waits is found in the queue, by its process, and not by what is remembered of it.
/// What the store has, or is being given, is cleared by a revision, for as long as the connection is remembered; and
/// none is let go of while something of it waits.
extension FlowCore {
    // MARK: - A later answer

    /// Puts right what was handed over on a provisional answer about a process, now that there is another. The final
    /// answer replaces the provisional one, once. An answer that names a browser counts though it is not final, and so
    /// does one that finds the program in a browser's place with nobody known to have signed it.
    ///
    /// A first record that still waits is made what it would have been, had the answer come before it was handed over.
    /// One that is written, or being written, is revised: as there is room while its connection is open, and whether
    /// there is room or not, over or open, where its far end may not be kept.
    mutating func putRight(_ process: ProcessKey, _ answer: FlowAnswer) {
        let change = correction(of: process, answer)
        // Even a provisional answer can already know the signature. Take it once, before forgetting an ended
        // connection. A first record put right in place or a revision already tells the store.
        guard let record = answer.records.first, record.signing.isKnown, let told = try? joiner.stored(record)
        else {
            putRight(change)
            return
        }
        if let last = exitChecks[process]?.unsigned, !hasProvisional(of: process) {
            queue.append(.signature(FlowSignature(process: told, connection: last)))
            isCommitDue = true
        }
        let over = ended.takeUnsigned(of: process)
        let corrected = putRight(change)
        guard change?.keepsFarEnds != false else { return }
        for id in over + open.takeUnsigned(of: process) where corrected.attributed[id] == nil {
            queue.append(.signature(FlowSignature(process: told, connection: id)))
            isCommitDue = true
        }
    }

    @discardableResult
    private mutating func putRight(_ change: FlowCorrection?) -> FlowCorrected {
        guard let correction = change else { return FlowCorrected() }
        var corrected = queue.putRight(correction)
        counts.farEndsTakenBack.beforeStored += corrected.takenBack
        for connection in corrected.settled {
            open.forgetFarEnd(of: connection)
        }
        let kept = putRightOpen(correction, &corrected) + putRightOver(correction, &corrected)
        if let sample = correction.revisions.values.first?.attribution {
            noteUnsigned(sample, decision(for: sample), connections: kept)
        }
        return corrected
    }

    /// What an answer says of the connections handed over before it, or `nil` when it changes nothing.
    ///
    /// An answer that names a session and does not know its program takes nothing back from what was written for that
    /// session: what is remembered of those connections still knows it, and there are never two programs of one session
    /// (actors-and-agents §4). What was written under another name goes: whose it was is known to be wrong, and nothing
    /// says that the session it was of is no browser's.
    private mutating func correction(of process: ProcessKey, _ answer: FlowAnswer) -> FlowCorrection? {
        guard answer.answer != nil else { return nil }
        let awaited = open.provisional(of: process)
        let over = ended.flows(of: process)
        let program = rootProgram(of: answer, remembered: awaited.compactMap { open[$0]?.owner } + over.map(\.owner))
        // How each was joined is all that differs between them, so the answer is made into a few attributions. One is
        // made though none is awaited, for what it says of the process.
        let joined = Set(awaited.compactMap { open[$0]?.joinFlags } + over.map(\.joinFlags) + [.provisional])
        var openings: [JoinFlags: FlowJoined] = [:]
        var revisions: [JoinFlags: FlowJoined] = [:]
        for joinFlags in joined {
            let kept = joinFlags.subtracting([.provisional, .afterWait, .mayHaveLostSession])
            openings[joinFlags] = try? FlowJoined(joiner.attribution(
                of: .known(process), answer, circumstances(kept, of: answer, program)
            ))
            revisions[joinFlags] = try? FlowJoined(joiner.attribution(
                of: .known(process), answer, circumstances(kept.union(.revised), of: answer, program)
            ))
        }
        let isAwaited = !awaited.isEmpty || !over.isEmpty
        guard let sample = openings.values.first?.attribution, openings.count == joined.count,
              revisions.count == joined.count
        else {
            counts.recordsRefused += isAwaited ? 1 : 0
            return nil
        }
        let decision = decision(for: sample)
        // What had its final answer is not of this session. Only that the session is a browser's counts for it, and not
        // that nothing says so. Outside a session what the program is or may be counts, and not that this answer may
        // have lost a session.
        let clearsSettled = switch decision {
        case .kept, .rootNotKnown, .sessionMayBeLost: false
        case .browser, .unreadInPlace: true
        case .mayBeBrowser, .actorNotKnown: sample.session == nil
        }
        // The signature of a program in a browser's place may never come, and what it did before would then stay.
        let isTold = answer.isFinal || decision == .browser || decision == .unreadInPlace
        guard isTold, isAwaited || clearsSettled else { return nil }
        return FlowCorrection(
            process: process,
            isFinal: answer.isFinal,
            keepsFarEnds: decision.isKept,
            clearsSettled: clearsSettled,
            awaited: Set(awaited + over.map(\.connection)),
            openings: openings,
            revisions: revisions
        )
    }

    /// Those that are open. Gives how many keep their far end by the final answer.
    private mutating func putRightOpen(_ correction: FlowCorrection, _ corrected: inout FlowCorrected) -> Int {
        var kept = 0
        for connection in open.provisional(of: correction.process) {
            guard let flow = open[connection] else { continue }
            let keepsFarEnd = flow.farEnd != nil && correction.keepsFarEnds
            let isTakenBack = flow.farEnd != nil && !correction.keepsFarEnds
            var given: FlowJoined?
            if corrected.take(connection) {
                given = correction.openings[flow.joinFlags]
                counts.revisions += 1
            } else if isTakenBack || (correction.isFinal && room >= 1) {
                given = correction.revisions[flow.joinFlags].flatMap {
                    revise(connection, of: flow.owner, $0, keepsFarEnd: keepsFarEnd, isTakenBack: isTakenBack)
                }
            }
            guard let given else { continue }
            open.revise(connection, given, keepsFarEnd: keepsFarEnd)
            kept += keepsFarEnd ? 1 : 0
        }
        return kept
    }

    /// Those that are over. One that keeps its far end is not revised, and is let go of once it is written. Gives how
    /// many those are.
    private mutating func putRightOver(_ correction: FlowCorrection, _ corrected: inout FlowCorrected) -> Int {
        let over = ended.flows(of: correction.process)
        guard !over.isEmpty else { return 0 }
        // Of one that is being written nothing is said yet of what was learned, and the write may fail.
        let beingOpened = correction.keepsFarEnds ? queue.beingOpened : []
        for flow in over {
            if corrected.take(flow.connection) {
                counts.revisions += 1
            } else if !correction.keepsFarEnds, let given = correction.revisions[flow.joinFlags] {
                _ = revise(flow.connection, of: flow.owner, given, keepsFarEnd: false, isTakenBack: true)
            }
        }
        let before = ended.count
        ended.remove { $0.process == correction.process && !beingOpened.contains($0.connection) }
        return correction.keepsFarEnds ? before - ended.count : 0
    }

    /// Hands over the revision of a connection of an owner's, and gives who it is from then on, or `nil` if the store
    /// could not hold it. One that takes a far end back is written at once.
    private mutating func revise(
        _ connection: ConnectionID,
        of owner: FlowOwner,
        _ joined: FlowJoined,
        keepsFarEnd: Bool,
        isTakenBack: Bool
    ) -> FlowJoined? {
        guard let revision = try? FlowRevision(
            connection: connection,
            attribution: joined.attribution,
            keepsFarEnd: keepsFarEnd
        ) else {
            counts.recordsRefused += 1
            return nil
        }
        counts.revisions += 1
        queue.append(.change(.revised(revision), owner: owner))
        if isTakenBack {
            counts.farEndsTakenBack.afterStored += 1
            isCommitDue = true
        }
        return joined
    }

    // MARK: - A write that did not succeed

    /// Takes the far ends that were taken back meanwhile out of what a write that did not succeed held, which waits
    /// again, and counts them as never stored.
    mutating func takeBackWhatWaits() {
        let takenBack = queue.takeBackFarEnds()
        counts.farEndsTakenBack.beforeStored += takenBack.revised + takenBack.settled.count
        counts.farEndsTakenBack.afterStored -= takenBack.revised
        for connection in takenBack.settled {
            open.forgetFarEnd(of: connection)
        }
    }

    // MARK: - Those that are over

    /// Whether anything handed over on a provisional answer about a process may still change.
    func hasProvisional(of process: ProcessKey) -> Bool {
        !open.provisional(of: process).isEmpty || ended.holds(process)
    }

    /// Remembers a connection that is over, where a later answer may still take its far end back. Its process is asked
    /// about until then.
    mutating func remember(ended connection: ConnectionID, _ flow: OpenFlow, at moment: FlowMoment) {
        guard let process = flow.process, flow.joinFlags.contains(.provisional) else { return }
        ended.add(EndedFlow(
            connection: connection, process: process, owner: flow.owner, joinFlags: flow.joinFlags,
            ended: moment.elapsed, needsSignature: flow.needsSignature
        ))
        asks.ask(process, at: moment.elapsed + limits.askForFinal)
    }

    /// Counts connections that keep their far end by a final answer that has no signature, which will never come.
    mutating func noteUnsigned(_ final: FlowAttribution, _ decision: BrowserDecision, connections: Int = 1) {
        if decision == .kept(.path), final.process?.signing.value == nil {
            counts.farEndsUnsettled.unsigned += connections
        }
    }

    /// Lets go of the connections that have been over for as long as an answer is waited for, and of the oldest over
    /// the most that are remembered: of each only once nothing of it waits to be written. Done when a write is over
    /// and at each regular commit, which is when that changes.
    mutating func letGoOfEnded(at moment: FlowMoment) {
        let old = moment.elapsed - limits.endedWait
        guard ended.mayLetGo(through: old) else { return }
        let waiting = queue.connections
        let gone = ended.letGo(through: old) { waiting.contains($0) }
        counts.farEndsUnsettled.timeLimit += gone.timeLimit
        counts.farEndsUnsettled.roomLimit += gone.roomLimit
    }

    /// The last write of a quit is done: counts the far ends that are stored on an answer that was still provisional.
    /// An answer that comes now changes nothing any more.
    mutating func countUnsettled() {
        let left = open.flows.values.count { $0.farEnd != nil && $0.joinFlags.contains(.provisional) }
        counts.farEndsUnsettled.quitting += left + ended.count
        ended = FlowEndedList(limit: limits.ended)
        open = FlowOpenMap()
        queue.clear()
    }
}
