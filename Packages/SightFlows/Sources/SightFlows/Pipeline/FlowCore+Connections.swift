// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet

/// A connection, from its first record to its last.
extension FlowCore {
    /// Why a connection is written though it is not known whether it is a browser's.
    enum Unsettled: Sendable, Hashable {
        /// It was held as long as one may be.
        case timeLimit
        /// Its room was needed for a newer one.
        case roomLimit
        /// Sight is quitting.
        case quitting
    }

    // MARK: - Records

    /// Takes in a record: a connection's first, or a later one of a connection held or handed over. Only a first one
    /// may begin a connection, and a later one that contradicts it is left out.
    mutating func take(
        _ record: ObservedConnection,
        from source: ConnectionProviderID,
        mayBegin: Bool,
        at moment: FlowMoment
    ) {
        guard let run = lanes[source]?.run, let offset = lanes[source]?.offset else { return }
        if lanes[source]?.erased.contains(record.id) == true {
            if record.end != nil {
                lanes[source]?.erased.remove(record.id)
            }
            return
        }
        let facts = try? FlowFacts(record, sighted: record.sighted) { $0.addingTimeInterval(offset) }
        guard let facts, run.run.allows(facts) else { return counts.recordsRefused += 1 }
        if let flow = open[record.id], flow.source == source, flow.process == facts.process.value {
            update(flow, facts, at: moment)
        } else if let flow = waiting[record.id], flow.facts.isSameConnection(as: facts), flow.endInsideGap == nil {
            noteFarEnd(facts, first: flow.facts.farEnd)
            waiting.change(record.id) { $0.facts = facts.with(flow.facts.farEnd) }
        } else if mayBegin, open[record.id] == nil, waiting[record.id] == nil {
            begin(facts, at: moment)
        } else {
            counts.recordsRefused += 1
        }
    }

    /// A connection's first record: it is held, and its process asked about.
    private mutating func begin(_ facts: FlowFacts, at moment: FlowMoment) {
        if let floor = sessions.floor, facts.firstSeen < floor {
            // It is from before the person erased. While it is open its later records are passed over too.
            if facts.end == nil {
                lanes[facts.source]?.erased.insert(facts.connection)
            }
            return
        }
        if waiting.count >= limits.held, let oldest = waiting.oldest {
            write(oldest.facts.connection, unsettledFor: .roomLimit, at: moment)
        }
        waiting.hold(HeldFlow(
            facts: facts,
            readBefore: lanes[facts.source]?.reached ?? lanes[facts.source]?.run?.run.started ?? facts.firstSeen,
            since: moment.elapsed,
            isInsideProcessGap: sessions.isInsideGap(facts.lastSeen)
        ))
        if facts.process.value == nil {
            // Nothing can be asked, and nothing will be learned.
            write(facts.connection, unsettledFor: nil, at: moment)
        } else if isQuitting {
            write(facts.connection, unsettledFor: .quitting, at: moment)
        } else if let process = facts.process.value {
            asks.ask(process, at: moment.elapsed + limits.firstAsk)
        }
    }

    /// A later record of a connection handed over, with the far end its row has.
    private mutating func update(_ flow: OpenFlow, _ facts: FlowFacts, at moment: FlowMoment) {
        if let farEnd = flow.farEnd {
            noteFarEnd(facts, first: farEnd)
            queue.append(.change(.updated(facts.with(farEnd)), owner: flow.owner))
        } else {
            noteRecent(facts, at: moment)
            queue.append(.change(.updated(facts.farEndNotKept()), owner: flow.owner))
        }
        if facts.end != nil {
            ended(facts.connection, facts.process.value, at: moment)
        }
    }

    /// Holds a far end that is not stored in memory, unless Sight is quitting.
    private mutating func noteRecent(_ facts: FlowFacts, at moment: FlowMoment) {
        if !isQuitting {
            tail.note(facts, at: moment)
        }
    }

    /// Counts a later record whose far end is not the first one's: the store keeps the first.
    private mutating func noteFarEnd(_ facts: FlowFacts, first: FlowFarEnd) {
        if facts.farEnd != first {
            counts.farEndsChanged += 1
        }
    }

    /// Ends a connection that a resync left out.
    mutating func endInsideGap(_ connection: ConnectionID, _ end: FlowEndInsideGap, at moment: FlowMoment) {
        if let flow = open[connection] {
            queue.append(.change(.endedInsideGap(end), owner: flow.owner))
            tail.end(connection, at: end.end.time, now: moment)
            ended(connection, flow.process, at: moment)
        } else {
            // The first gap it was missed in is the one it ended in.
            waiting.change(connection) { $0.endInsideGap = $0.endInsideGap ?? end }
        }
    }

    /// A connection handed over is over. Its process may be gone too, which is looked for once.
    private mutating func ended(_ connection: ConnectionID, _ process: ProcessKey?, at moment: FlowMoment) {
        let closed = open.close(connection)
        if let flow = closed, flow.farEnd != nil {
            remember(ended: connection, flow, at: moment)
        }
        checkExit(of: process, unsigned: closed?.needsSignature == true ? connection : nil, at: moment)
    }

    // MARK: - Writing one

    /// Hands over a connection whose question is still open: with what is known of it, and its far end not kept.
    /// `reason` is `nil` when the provider names no process for it.
    mutating func write(_ connection: ConnectionID, unsettledFor reason: Unsettled?, at moment: FlowMoment) {
        guard let flow = waiting[connection] else { return }
        let joinFlags: JoinFlags = reason == nil ? [] : .afterWait
        guard let attribution = try? attribution(of: flow, flow.answer, joinFlags) else {
            _ = waiting.release(connection)
            return counts.recordsRefused += 1
        }
        let decision = decision(for: attribution)
        write(flow, FlowJoined(attribution), decision, at: moment)
        guard !decision.isSettled else { return }
        switch (decision, reason) {
        // Of these two the wait is not what was too short, but what the answers know.
        case (.rootNotKnown, _): counts.farEndsNotKept.rootNotKnown += 1
        case (.sessionMayBeLost, _): counts.farEndsNotKept.sessionMayBeLost += 1
        case (_, nil): counts.farEndsNotKept.noProcess += 1
        case (_, .timeLimit): counts.farEndsNotKept.timeLimit += 1
        case (_, .roomLimit): counts.farEndsNotKept.roomLimit += 1
        case (_, .quitting): counts.farEndsNotKept.quitting += 1
        }
    }

    /// Hands over a connection, and counts it if a browser was ruled in or out.
    mutating func write(
        _ flow: HeldFlow,
        _ joined: FlowJoined,
        _ decision: BrowserDecision,
        at moment: FlowMoment
    ) {
        let (attribution, owner) = (joined.attribution, joined.owner)
        let connection = flow.facts.connection
        _ = waiting.release(connection)
        guard let run = lanes[flow.facts.source]?.run else { return }
        let facts = decision.isKept ? flow.facts : flow.facts.farEndNotKept()
        // The contract holds a provider to as many open connections as the map has room for.
        let hasRoom = facts.end != nil || open.count(of: facts.source) < ProviderStream.openRecordLimit
        guard hasRoom, let opening = try? FlowOpening(
            run: run.id,
            facts: facts,
            attribution: attribution,
            destination: facts.destination
        ) else { return counts.recordsRefused += 1 }
        count(decision)
        if !attribution.joinFlags.contains(.provisional) {
            noteUnsigned(attribution, decision)
        }
        queue.append(.change(.opened(opening), owner: owner))
        if !decision.isKept {
            noteRecent(flow.facts, at: moment)
        }
        let handed = OpenFlow(
            source: facts.source,
            farEnd: decision.isKept ? facts.farEnd : nil,
            process: flow.process,
            owner: owner,
            joinFlags: attribution.joinFlags,
            needsSignature: attribution.process?.signing.isKnown == false
        )
        guard facts.end == nil else {
            if decision.isKept {
                remember(ended: connection, handed, at: moment)
            }
            return checkExit(of: flow.process, unsigned: handed.needsSignature ? connection : nil, at: moment)
        }
        open.open(connection, handed)
        if let end = flow.endInsideGap {
            endInsideGap(connection, end, at: moment)
        } else if let process = flow.process, attribution.joinFlags.contains(.provisional) {
            asks.ask(process, at: moment.elapsed + limits.askForFinal)
        }
    }

    /// Asks once more about the process of a connection that is over, for its exit.
    private mutating func checkExit(of process: ProcessKey?, unsigned: ConnectionID?, at moment: FlowMoment) {
        guard let process, exitChecks.count < limits.held else { return }
        exitChecks[process] = ExitCheck(unsigned: unsigned ?? exitChecks[process]?.unsigned)
        asks.ask(process, at: moment.elapsed + limits.firstAsk)
    }

    private mutating func count(_ decision: BrowserDecision) {
        switch decision {
        case .kept(.session): counts.farEndsKept.inSession += 1
        case .kept(.signature): counts.farEndsKept.bySignature += 1
        case .kept(.path): counts.farEndsKept.byPath += 1
        case .browser: counts.farEndsNotKept.browser += 1
        case .mayBeBrowser, .unreadInPlace, .actorNotKnown, .rootNotKnown, .sessionMayBeLost: break
        }
    }

    // MARK: - Joining one

    /// Who a held connection is attributed to, by an answer.
    func attribution(
        of flow: HeldFlow,
        _ answer: FlowAnswer,
        _ joinFlags: JoinFlags = []
    ) throws(FlowValueRefusal) -> FlowAttribution {
        let joinFlags = flow.isInsideProcessGap ? joinFlags.union(.insideProcessGap) : joinFlags
        return try joiner.attribution(
            of: flow.facts.process, answer, circumstances(joinFlags, of: answer, rootProgram(of: answer))
        )
    }

    /// What a join is made under: how it is made, and what is known here of the answer's session.
    func circumstances(
        _ joinFlags: JoinFlags,
        of answer: FlowAnswer,
        _ rootProgram: FlowRootProgram?
    ) -> FlowJoiner.Circumstances {
        FlowJoiner.Circumstances(
            joinFlags: joinFlags,
            rootRunning: answer.answer?.attribution.session.flatMap { sessions.isRootRunning($0) },
            rootProgram: rootProgram
        )
    }

    /// What is known here of the program of an answer's session, which the answer itself may not know: from the session
    /// feed, or from what is remembered of other connections.
    func rootProgram(of answer: FlowAnswer, remembered owners: [FlowOwner] = []) -> FlowRootProgram? {
        guard let session = answer.answer?.attribution.session else { return nil }
        let told = sessions.rootProgram(of: session) ?? .notKnown(session)
        return owners.reduce(told) { $0.completed(by: $1.rootProgram) }
    }

    /// Whether the far end of a connection so attributed is stored, by the list in use.
    func decision(for attribution: FlowAttribution) -> BrowserDecision {
        BrowserRule.decision(for: BrowserEvidence(attribution), in: browsers)
    }
}
