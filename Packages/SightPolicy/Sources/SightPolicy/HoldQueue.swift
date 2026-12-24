// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet

/// The holds that wait, first the one the prompt shows (policy-engine §6).
///
/// A value with no clock of its own: every call takes the moment it is made, and first ends what was due by then, each
/// hold at its own deadline. So the filter, which decides, the app, which shows, and a test on a manual clock come to
/// the same ends however often each looks.
///
/// The filter calls `hold` for a flow the evaluator answered Hold for, and acts on every `HoldEnd` it is given. The app
/// follows the filter's messages with a queue of its own (`follow`), for the prompt. In demo mode one queue does both.
public struct HoldQueue: Sendable, Equatable {
    /// The most holds that wait. Past it, a flow is not asked about.
    public static let mostWaiting = 64

    /// The most holds of one actor that wait, in all its sessions, so that one cannot take up the whole queue. Past
    /// it, its flows are not asked about.
    public static let mostForOneActor = 16

    /// The settings the terms of a new hold are taken from.
    public var settings: PolicySettings

    /// Whether there is anybody to ask: whether the app is connected and its prompt can be seen.
    public private(set) var sight: PromptSight

    /// In the order their first flows were paused, but for the one the prompt names, which stays the first.
    private var waiting: [WaitingHold] = []

    /// The steady reading at which the last hold that waited here ended, or `nil` if none has. What the prompt names
    /// next it names from then on at the earliest.
    private var lastEnd: Int64?
    private var keptStops = KeptStops()

    /// Makes an empty queue.
    public init(settings: PolicySettings, sight: PromptSight) {
        self.settings = settings
        self.sight = sight
    }

    /// How many holds wait.
    public var count: Int {
        waiting.count
    }

    /// What the prompt shows, or would show if it could be seen, or `nil` if nothing waits.
    public var prompt: HoldPrompt? {
        guard let first = waiting.first else { return nil }
        return HoldPrompt(first, alsoWaiting: waiting.dropFirst().filter { $0.key.sharesPrompt(with: first.key) })
    }

    /// The steady reading at which the next hold ends if nobody answers, or `nil` if nothing waits. Whoever holds the
    /// queue calls `advance` then.
    public var nextDeadline: Int64? {
        waiting.map(\.deadline).min()
    }
}

// MARK: Holding a flow

public extension HoldQueue {
    /// Takes in a flow the evaluator answered Hold for, at the moment it was paused. A flow that waits already stays on
    /// its hold, whatever is said of it now: it gets one verdict.
    ///
    /// - Parameters:
    ///   - held: The flow.
    ///   - newHold: The identifier its hold gets if it opens one.
    mutating func hold(_ held: HeldFlow, newHold: HoldID) -> HoldAdmission {
        var ends = advance(to: held.paused)
        switch placement(of: held, key: HoldKey(held)) {
        case .notHeld:
            return HoldAdmission(outcome: .notHeld, ends: ends)
        case let .keptStopped(hold):
            let stop = KeptStop(hold: hold, flow: held.flow, stopped: held.paused)
            return HoldAdmission(outcome: .keptStopped(stop), ends: ends)
        case let .joins(index):
            waiting[index].join(held)
            let request = HoldRequest(hold: waiting[index].id, flow: held, terms: waiting[index].terms)
            return HoldAdmission(outcome: .waits(request), ends: ends)
        case .opens:
            let request = HoldRequest(hold: newHold, flow: held, terms: HoldTerms(settings: settings, for: held))
            follow(request)
            return HoldAdmission(outcome: .waits(request), ends: ends)
        case let .endsAtOnce(ending):
            let hold = WaitingHold(id: newHold, first: held, terms: HoldTerms(settings: settings, for: held))
            ends.append(HoldEnd(hold, ending, at: held.paused))
            return HoldAdmission(outcome: .endedAtOnce, ends: ends)
        }
    }

    /// Takes a flow off its hold when the program closes it. The hold waits on to its deadline, so that a retry can
    /// join it. The app is told, so that its prompt counts what still waits (`follow(closed:)`).
    mutating func flowClosed(_ flow: ConnectionID, at now: HoldMoment) -> [HoldEnd] {
        let ends = advance(to: now)
        follow(closed: flow)
        return ends
    }
}

extension HoldQueue {
    /// What becomes of a flow the evaluator answered Hold for.
    enum Placement: Equatable {
        /// It goes through and nothing is left of it: it is another person's (`HeldFlow.isOtherAccount`).
        case notHeld
        /// The person kept the same subject and target stopped, by answering this hold: it is stopped.
        case keptStopped(HoldID)
        /// It joins the waiting hold at this index, or waits on it already.
        case joins(Int)
        /// It opens a hold of its own.
        case opens
        /// Its hold ends as it opens, with nobody asked.
        case endsAtOnce(HoldEnding)
    }

    /// The one place that decides whether a new flow gets an earlier answer, joins a hold, opens one, or is not asked
    /// about at all.
    ///
    /// The earlier answer comes before the app's absence: it stands with no app connected, where the default could let
    /// the flow pass.
    func placement(of held: HeldFlow, key: HoldKey) -> Placement {
        if let index = waiting.firstIndex(where: { $0.holds(held.flow) }) {
            return .joins(index)
        }
        guard !held.isOtherAccount else { return .notHeld }
        if let hold = keptStops.hold(for: held, at: held.paused.steady) {
            return .keptStopped(hold)
        }
        let unasked = HoldTerms(settings: settings, for: held).unanswered(wasAsked: false)
        guard sight != .noApp else { return .endsAtOnce(.noApp(unasked)) }
        if let index = waiting.firstIndex(where: { $0.key == key && $0.hasRoom }) {
            return .joins(index)
        }
        let ofActor = waiting.count { $0.key.retry.subject.countsWith(key.retry.subject) }
        return waiting.count < Self.mostWaiting && ofActor < Self.mostForOneActor
            ? .opens : .endsAtOnce(.noRoom(unasked))
    }
}

// MARK: Ending holds

public extension HoldQueue {
    /// Ends every hold that was due by now, each at its own deadline and in that order.
    mutating func advance(to now: HoldMoment) -> [HoldEnd] {
        var ends: [HoldEnd] = []
        while let index = nextDue(by: now.steady) {
            let due = waiting[index]
            let moment = due.first.paused.moved(toSteady: due.deadline)
            let verdict = due.unanswered(at: due.deadline)
            ends += end(at: moment) { hold in hold.id == due.id ? .timedOut(verdict) : nil }
        }
        keptStops.expire(at: now.steady)
        return ends
    }

    /// Takes the person's answer to a hold.
    ///
    /// Keep stopped covers every hold for the prompt's actor and destination, whatever the prompt had drawn and
    /// whatever server name a program gave (`HoldTarget.all(_:)`), and is remembered for the retries of each. A hold
    /// whose flows would all be stopped now if they were tried again ends with it. Allow once covers the flows it names
    /// on this hold. What waits on it besides, which the person was not shown, waits on, on a hold of its own. A
    /// session grant or a scope entry covers this session's holds for the same destination that offer it too, whole: it
    /// is in force by then. None ends what the person kept stopped at another destination. The record of a hold says
    /// how many of its flows the prompt had not drawn yet.
    ///
    /// - Parameters:
    ///   - resolution: The answer.
    ///   - now: When it was given.
    ///   - newHold: The identifier the hold of its own gets, if there is one. It is one no hold ever had, the answered
    ///     hold included: an answer names a hold, and must not find another under its name.
    mutating func resolve(_ resolution: HoldResolution, at now: HoldMoment, newHold: HoldID) -> HoldReply {
        var ends = advance(to: now)
        var left: [HoldRequest] = []
        guard let index = waiting.firstIndex(where: { $0.id == resolution.hold }) else {
            return HoldReply(result: .notWaiting, ends: ends)
        }
        let named = waiting[index]
        let choice = resolution.answer.choice
        guard named.choices.contains(choice) else {
            return HoldReply(result: .choiceNotOffered, ends: ends)
        }
        let drawn = Set(resolution.drawn)
        switch resolution.answer {
        case .keepStopped:
            let shared = waiting.filter { $0.key.sharesPrompt(with: named.key) }
            let targets = Set(shared.flatMap(\.retryKeys).map(\.target))
            for hold in waiting where hold.isKeptStopped(with: named.key, at: targets) {
                keptStops.remember(hold, named: named.key.retry.target, covering: targets, at: now)
            }
            ends += end(at: now, drawn: drawn) { [keptStops] in
                $0.isKeptStopped(with: named.key, at: targets) || $0.isKeptStopped(by: keptStops, at: now.steady)
                    ? .keptStopped : nil
            }
        case let .allowOnce(flows):
            guard flows.contains(where: named.holds) else {
                return HoldReply(result: .choiceNotOffered, ends: ends)
            }
            let others = waiting[index].keep(only: Set(flows))
            if let first = others.first {
                let terms = named.terms.leaving(first, from: named.first)
                left = others.map { HoldRequest(hold: newHold, flow: $0, terms: terms) }
            }
            ends += end(at: now, leaving: left, drawn: drawn) { $0.id == named.id ? .allowedOnce : nil }
        case let .allowForSession(grant):
            guard grant.kind == .session, grant.isLive(at: now.wall), named.first.reach.isAllowed(by: .grant(grant))
            else { return HoldReply(result: .grantDoesNotFit, ends: ends) }
            ends += end(at: now, drawn: drawn) {
                $0.isCovered(by: choice, to: named) ? .allowedForSession(grant.id) : nil
            }
        case .addToScope:
            keptStops.forget { $0.sharesEntry(with: named.first.reach) }
            ends += end(at: now, drawn: drawn) { $0.isCovered(by: choice, to: named) ? .addedToScope : nil }
        }
        return HoldReply(result: .taken, ends: ends, left: left)
    }

    /// Ends the holds a pause covers, as stopped: those of one actor, or of every agent and bot when `nil`. A pause
    /// leaves what the person kept stopped as it is, and so does its end.
    mutating func pause(_ actor: ActorRef?, at now: HoldMoment) -> [HoldEnd] {
        advance(to: now) + end(at: now) { $0.isPaused(by: actor) ? .stoppedByPause : nil }
    }

    /// Notes whether there is anybody to ask, from this moment on. The app tells its own queue and the filter's of the
    /// same moment, so the countdown is one.
    ///
    /// - With no app, everything that waits ends at once, each as a hold nobody was asked about: what the prompt named
    ///   had not had its whole countdown.
    /// - While the prompt cannot be seen, no countdown runs. A hold waits to its cap and ends there as one nobody was
    ///   asked about, unless the prompt comes back in sight and it then has its whole countdown, from the start.
    mutating func setSight(_ sight: PromptSight, at now: HoldMoment) -> [HoldEnd] {
        let ends = advance(to: now)
        self.sight = sight
        switch sight {
        case .noApp:
            return ends + end(at: now) { .noApp($0.unanswered(at: now.steady)) }
        case .outOfSight:
            for index in waiting.indices {
                waiting[index].shown = nil
            }
        case .inSight:
            showFirst(at: now.steady)
        }
        return ends
    }

    /// The index of the hold due first by a steady reading, or `nil` if none is. Of two due together, the one that
    /// waited first.
    private func nextDue(by steady: Int64) -> Int? {
        waiting.indices.filter { waiting[$0].deadline <= steady }.min { waiting[$0].deadline < waiting[$1].deadline }
    }

    /// Ends the holds `ending` gives an ending for, puts what an answer left waiting on a hold of its own, then lets
    /// the prompt name the next one. `drawn` has the flows that were on the prompt an answer was given on, and is empty
    /// for an ending that is no answer.
    private mutating func end(
        at moment: HoldMoment,
        leaving left: [HoldRequest] = [],
        drawn: Set<ConnectionID> = [],
        _ ending: (WaitingHold) -> HoldEnding?
    ) -> [HoldEnd] {
        var ends: [HoldEnd] = []
        waiting.removeAll { hold in
            guard let ending = ending(hold) else { return false }
            ends.append(HoldEnd(hold, ending, at: moment, drawn: drawn))
            return true
        }
        if !ends.isEmpty {
            lastEnd = moment.steady
        }
        left.forEach { place($0) }
        showFirst(at: moment.steady)
        return ends
    }
}

// MARK: What Keep stopped covers

public extension HoldQueue {
    /// The stop for a flow that `decision` lets through, if the person kept the same program and destination stopped.
    /// The flow is given as it would be if it were held at its start.
    ///
    /// An upload is held only once it is under way, so without this every retry would send as much again before it was
    /// held. What a rule or a scope entry surely covers is not stopped, and nor is anything in Watch, which stops only
    /// for a pause and the person's Stop rules (`docs/decisions.md` #51): the evaluator says so
    /// (`Decision.outweighsKeepStopped`). What a grant lets through is stopped: one for this very destination ended the
    /// memory when it was given, so while the memory stands the grant is for another, such as this host's address. But
    /// it goes through where only its address was kept stopped, since the grant may be for the host.
    func keptStop(letThrough flow: HeldFlow, by decision: Decision) -> KeptStop? {
        guard !keptStops.isEmpty, !flow.isOtherAccount, !decision.outweighsKeepStopped,
              let hold = keptStops.hold(for: flow, at: flow.paused.steady, isGranted: decision.reason == .grant)
        else { return nil }
        return KeptStop(hold: hold, flow: flow.flow, stopped: flow.paused)
    }

    /// Ends what the person kept stopped where a change they made anywhere but on the prompt now allows it. When that
    /// change ends or is undone, they are asked again.
    ///
    /// Whoever gives a grant tells the filter of it: review, a connection's detail strip, and any other place that
    /// gives one. A grant alone does not let a retry through (`keptStop(letThrough:by:)`), so without this the person
    /// allows the destination and the program is still stopped.
    mutating func allow(_ change: PolicyChange) {
        keptStops.forget { $0.isAllowed(by: change) }
    }

    /// Ends what the person kept stopped for a session that ended. A hold of that session waits on, and an answer to
    /// it lasts an hour, as for a program with no session.
    mutating func sessionEnded(_ root: SessionRoot) {
        keptStops.sessionEnded(root)
    }

    /// How many answers of Keep stopped are remembered, at most `KeptStops.most`.
    internal var keptStopCount: Int {
        keptStops.count
    }
}

// MARK: Following the filter

public extension HoldQueue {
    /// Takes in a request from the filter: its flow joins the hold it names, or opens it on the request's terms. One
    /// past what may wait is dropped, since the filter does not hold it either. So is another person's.
    mutating func follow(_ request: HoldRequest) {
        if place(request) {
            showFirst(at: request.flow.paused.steady)
        }
    }

    /// Takes in the holds the filter ended with nobody's answer.
    mutating func follow(_ ends: [HoldEnd]) {
        follow(ends, leaving: [])
    }

    /// Takes in what came of an answer: the holds that ended, and the flows it left waiting.
    mutating func follow(_ reply: HoldReply) {
        follow(reply.ends, leaving: reply.left)
    }

    /// Takes in that a held flow closed: the program gave up on it. Its hold waits on.
    mutating func follow(closed flow: ConnectionID) {
        for index in waiting.indices {
            waiting[index].leave(flow)
        }
    }

    /// Takes out the holds that ended, each at its own moment, and puts in what the last of them left waiting before
    /// the prompt names the next one, as `end(at:leaving:_:)` does.
    ///
    /// A hold shown later than an answer that left something was shown because this queue ended the answered one by its
    /// own look, at a deadline that the filter had the answer before. It goes back to its turn, so that what was left
    /// comes before it here too. No other end takes it back: its countdown runs, and an end that is heard of late says
    /// nothing of it.
    private mutating func follow(_ ends: [HoldEnd], leaving left: [HoldRequest]) {
        for (index, end) in ends.enumerated() {
            let moment = end.ended.steady
            if waiting.contains(where: { $0.id == end.hold }) {
                waiting.removeAll { $0.id == end.hold }
                lastEnd = max(lastEnd ?? moment, moment)
            }
            if index == ends.count - 1, !left.isEmpty {
                for guess in waiting.indices where waiting[guess].shown.map({ $0 > moment }) ?? false {
                    waiting[guess].shown = nil
                }
                lastEnd = moment
                left.forEach { place($0) }
            }
            showFirst(at: moment)
        }
    }

    /// Puts a flow on the hold it waits on, and tells whether that opened the hold.
    ///
    /// A hold comes after those whose first flow was paused before its own, as if every flow had been asked about when
    /// it was paused. It never comes before the one the prompt names: that one stays until it ends.
    @discardableResult
    private mutating func place(_ request: HoldRequest) -> Bool {
        guard !request.flow.isOtherAccount else { return false }
        if let index = waiting.firstIndex(where: { $0.id == request.hold }) {
            waiting[index].join(request.flow)
            return false
        }
        guard waiting.count < Self.mostWaiting else { return false }
        let hold = WaitingHold(id: request.hold, first: request.flow, terms: request.terms)
        let after = waiting.firstIndex { $0.shown == nil && $0.first.paused.steady > hold.first.paused.steady }
        waiting.insert(hold, at: after ?? waiting.endIndex)
        return true
    }

    /// Starts the countdown of the hold at the head of the queue, if it has not started and the prompt can be seen: the
    /// prompt names it from now, or from when the hold before it ended, if this one's request was longer on its way.
    /// One whose cap is up at this very moment is not shown: `advance` ends it next.
    private mutating func showFirst(at steady: Int64) {
        guard sight == .inSight, let first = waiting.first, first.shown == nil else { return }
        let start = max(steady, first.first.paused.steady, lastEnd ?? steady)
        guard first.terms.latest > start else { return }
        waiting[0].shown = start
    }
}
