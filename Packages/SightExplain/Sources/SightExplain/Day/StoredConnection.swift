// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightFlows
import SightNet

/// A stored connection in the pages' words, as it can be told of twice: as it was first seen, and as it stands.
struct StoredConnection {
    /// How the day stands around a connection when it is told of. All of it can change while the connection's own row
    /// does not.
    struct Reading {
        /// Its run, with the latest look.
        let run: FlowRunRecord

        /// The longest time between two of the run's looks that day, or `nil` when none is stored.
        let longestInterval: Duration?

        let gaps: DayGaps

        /// How far the day's connections were read.
        let through: Date

        /// What the times are told by. In here they are the store's.
        let clock: DayClock
    }

    /// Its facts, as they are stored, or as they will be once the store has cleared where it went.
    let facts: FlowFacts
    /// The store's count of its changes.
    let revision: Int64
    /// The run that reported it.
    let runID: FlowRunID

    private let run: FlowRun
    private let subject: Subject
    private let tool: ConnectionActivity.Tool
    private let destination: Destination
    private let firstContact: ConnectionActivity.FirstContact

    /// Reads a record of a run, or gives `nil` for one that no page can say, which then counts as one that could not be
    /// read:
    ///
    /// - It holds what its own source cannot know (`FlowRun.allows(_:)`), as a host's name on a day whose source has no
    ///   names. The pages take a connection as they are given it and would show the name, so this is where such a
    ///   record is refused.
    /// - Its provider did not say where it went.
    /// - Its parts contradict each other.
    ///
    /// One whose far end the store is to clear by the list of browsers in the names is read as if it had, before
    /// anything is made of it (`../decisions.md` #98). Nothing after this knows that the store has the place still.
    init?(_ stored: FlowRecord, of run: FlowRun, names: DayNames) {
        let isToClear = !stored.facts.isFarEndNotKept && names.browsers.clearsFarEnd(of: stored.attribution)
        let account = stored.account(in: run)
        guard let record = isToClear ? try? stored.farEndNotKept() : stored,
              run.allows(record.facts),
              let subject = try? Subject.stored(record, account: account, names: names),
              let destination = try? Destination.stored(record, account: account, names: names),
              let firstContact = try? ConnectionActivity.FirstContact.stored(record, of: run)
        else { return nil }
        facts = record.facts
        revision = record.revision
        runID = record.run
        self.run = run
        self.subject = subject
        self.destination = destination
        self.firstContact = firstContact
        tool = ConnectionActivity.Tool(record.attribution)
    }

    /// Whether an earlier record must go. A burst and Network keep the weakest name they saw, so a revision
    /// changing an app's registry name needs a fresh book too, even where the new name is stronger.
    func takesBack(_ told: StoredConnection) -> Bool {
        if subject.kind == .app, subject.id == told.subject.id, subject.name != told.subject.name,
           subject.name.isRegistered || told.subject.name.isRegistered
        {
            return true
        }
        return facts.isFarEndNotKept && !told.facts.isFarEndNotKept
            || subject.account == .another && told.subject.account == .person
    }

    /// Whether it is over.
    var isOver: Bool {
        facts.end != nil
    }

    /// The latest moment that telling of it as it stands reports: its end, or its last sighting.
    func moment(_ reading: Reading) -> Date {
        max(lastSeen(reading), facts.end?.time ?? .distantPast)
    }

    /// For one that ended after the day was read, the last look that saw it open and was read. It is `nil` where the
    /// source has no looks: such a source is told of each change, and the day has not come to this one.
    func lastLook(_ reading: Reading) -> Date? {
        isOver && run.hasLooks ? max(facts.firstSeen, min(facts.lastSeen, reading.through)) : nil
    }

    /// The connection as it was seen at a moment, the first time or later: open, and with nothing said of what it
    /// carried.
    func open(at moment: Date, _ reading: Reading) -> ConnectionActivity? {
        activity(reading, lastSeen: moment, end: nil, bytes: .unknown(run.bytesReasonInsideGap))
    }

    /// The connection as it stands.
    func latest(_ reading: Reading) -> ConnectionActivity? {
        let end = facts.end.map { ConnectionEnd(time: reading.clock.shown($0.time), isExact: $0.isExact) }
        return activity(reading, lastSeen: lastSeen(reading), end: end, bytes: facts.bytes)
    }

    /// Until when it was known to be open, for one that is open no later than the day was read.
    ///
    /// Of one that ended inside a gap nothing says when it closed. A source that looks last saw it at its latest look,
    /// which is stored. One that is told of each connection would have been told of its end until the gap began, so it
    /// was open until then, or until its last record if that is later (`LedgerInputs`).
    private func lastSeen(_ reading: Reading) -> Date {
        guard let end = facts.end else {
            return max(facts.firstSeen, min(reading.run.lastSeen(of: facts), reading.through))
        }
        guard end.isInsideGap, !run.hasLooks,
              let gapStart = reading.gaps.start(before: end.time, of: facts.source)
        else { return facts.lastSeen }
        return max(facts.lastSeen, min(gapStart, end.time))
    }

    private func activity(
        _ reading: Reading,
        lastSeen: Date,
        end: ConnectionEnd?,
        bytes: FlowFact<ByteCounts>
    ) -> ConnectionActivity? {
        try? ConnectionActivity(
            id: facts.connection,
            subject: subject,
            tool: tool,
            destination: destination,
            remote: facts.remote.reading,
            direction: facts.direction.reading,
            bytes: bytes.reading,
            firstSeen: reading.clock.shown(facts.firstSeen),
            firstSeenIsStart: facts.firstSeenIsStart,
            lastSeen: reading.clock.shown(lastSeen),
            end: end,
            firstContact: firstContact,
            verdict: nil,
            reason: nil,
            hold: nil,
            coverage: run.coverage,
            // `nil` would say that the source is told of every connection as it happens.
            interval: run.hasLooks ? reading.longestInterval ?? .zero : nil
        )
    }
}

private extension FlowRecord {
    /// The record as the store has it once it has cleared where the connection went.
    func farEndNotKept() throws(FlowValueRefusal) -> FlowRecord {
        let facts = facts.farEndNotKept()
        return try FlowRecord(
            revision: revision,
            run: run,
            facts: facts,
            actorID: actorID,
            sessionID: sessionID,
            attribution: attribution,
            destination: facts.destination,
            firstContact: FlowFirstContact(forActor: .unknown(.notKept), forMac: .unknown(.notKept))
        )
    }
}

private extension ConnectionActivity.FirstContact {
    /// Whether a stored connection was a first contact. Where a source has no names it is not given: the store then
    /// knows that an address is new, and a service that moves to another of its addresses is not. One whose far end
    /// was not kept says that of itself, whatever its source has.
    static func stored(_ record: FlowRecord, of run: FlowRun) throws(InputRefusal) -> ConnectionActivity.FirstContact {
        guard run.coverage.hostName != .unavailable || record.facts.isFarEndNotKept else {
            return try ConnectionActivity.FirstContact(
                forActor: .unknown(.notCovered),
                forMac: .unknown(.notCovered)
            )
        }
        return try ConnectionActivity.FirstContact(
            forActor: record.firstContact.forActor.reading,
            forMac: record.firstContact.forMac.reading
        )
    }
}

private extension ConnectionActivity.Tool {
    init(_ attribution: FlowAttribution) {
        self = switch attribution.tool {
        case .subjectItself: .subjectItself
        case .namedByProcess: attribution.process?.name.value.map { .named($0) } ?? .notKnown(.notReported)
        case let .notKnown(code): .notKnown(code.reason ?? .notReported)
        }
    }
}

extension FlowFact {
    /// The fact as the pages read it. One that Sight had and did not keep is not reported here, and what it is a fact
    /// of says that it was not kept (`Destination.Naming.notKept`).
    var reading: Observed<Value> {
        observed ?? .unknown(.notReported)
    }
}
