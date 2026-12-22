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
    /// The most holds that wait. Past it, the default applies at once.
    public static let mostWaiting = 64

    /// The settings the terms of a new hold are taken from.
    public var settings: PolicySettings

    /// Whether the app is connected, and so whether there is anybody to ask.
    public private(set) var hasApp: Bool

    private var waiting: [WaitingHold] = []
    private var keptStops = KeptStops()

    /// Makes an empty queue.
    public init(settings: PolicySettings, hasApp: Bool) {
        self.settings = settings
        self.hasApp = hasApp
    }

    /// How many holds wait.
    public var count: Int {
        waiting.count
    }

    /// What the prompt shows, or `nil` if nothing waits.
    public var prompt: HoldPrompt? {
        guard let first = waiting.first else { return nil }
        return HoldPrompt(
            hold: first.id,
            first: first.first,
            flowsWaiting: first.flows.count,
            alsoWaiting: waiting.dropFirst().filter { $0.key.sharesPrompt(with: first.key) }.map(\.id),
            deadline: first.deadline,
            choices: first.choices
        )
    }

    /// The steady reading at which the next hold ends if nobody answers, or `nil` if nothing waits. Whoever holds the
    /// queue calls `advance` then.
    public var nextDeadline: Int64? {
        waiting.map(\.deadline).min()
    }
}

// MARK: Holding a flow

public extension HoldQueue {
    /// Takes in a flow the evaluator answered Hold for, at the moment it was paused.
    ///
    /// - Parameters:
    ///   - held: The flow.
    ///   - newHold: The identifier its hold gets if it opens one.
    mutating func hold(_ held: HeldFlow, newHold: HoldID) -> HoldAdmission {
        var ends = advance(to: held.paused)
        let key = HoldKey(held)
        switch placement(of: held, key: key) {
        case let .keptStopped(hold):
            let stop = KeptStop(hold: hold, flow: held.flow, stopped: held.paused)
            return HoldAdmission(outcome: .keptStopped(stop), ends: ends)
        case let .joins(index):
            waiting[index].join(held.flow)
            let request = HoldRequest(hold: waiting[index].id, flow: held, terms: waiting[index].terms)
            return HoldAdmission(outcome: .waits(request), ends: ends)
        case .opens:
            let terms = HoldTerms(settings: settings, for: held)
            open(WaitingHold(id: newHold, first: held, terms: terms))
            return HoldAdmission(outcome: .waits(HoldRequest(hold: newHold, flow: held, terms: terms)), ends: ends)
        case let .endsAtOnce(ending):
            let hold = WaitingHold(id: newHold, first: held, terms: HoldTerms(settings: settings, for: held))
            ends.append(HoldEnd(hold, ending, at: held.paused))
            return HoldAdmission(outcome: .endedAtOnce, ends: ends)
        }
    }

    /// Takes a flow off its hold when the program closes it. The hold waits on to its deadline, so that a retry can
    /// join it.
    mutating func flowClosed(_ flow: ConnectionID, at now: HoldMoment) -> [HoldEnd] {
        let ends = advance(to: now)
        for index in waiting.indices {
            waiting[index].leave(flow)
        }
        return ends
    }
}

extension HoldQueue {
    /// What becomes of a flow the evaluator answered Hold for.
    enum Placement: Equatable {
        /// The person kept the same subject and target stopped, by answering this hold: it is stopped.
        case keptStopped(HoldID)
        /// It joins the waiting hold at this index.
        case joins(Int)
        /// It opens a hold of its own.
        case opens
        /// Its hold ends as it opens, with the default.
        case endsAtOnce(HoldEnding)
    }

    /// The one place that decides whether a new flow gets an earlier answer, joins a hold, opens one, or is not asked
    /// about at all.
    ///
    /// The earlier answer comes first: it stands with no app connected, where the default could let the flow pass.
    func placement(of held: HeldFlow, key: HoldKey) -> Placement {
        if let hold = keptStops.hold(for: key, at: held.paused.steady) {
            return .keptStopped(hold)
        }
        let onTimeout = HoldTerms(settings: settings, for: held).onTimeout
        guard hasApp else { return .endsAtOnce(.noApp(onTimeout)) }
        let same = waiting.indices.filter { waiting[$0].key == key }
        if let index = same.first(where: { waiting[$0].flows.contains(held.flow) })
            ?? same.first(where: { waiting[$0].hasRoom })
        {
            return .joins(index)
        }
        return waiting.count < Self.mostWaiting ? .opens : .endsAtOnce(.noRoom(onTimeout))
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
            ends += end(at: moment) { hold in hold.id == due.id ? .timedOut(due.terms.onTimeout) : nil }
        }
        keptStops.expire(at: now.steady)
        return ends
    }

    /// Takes the person's answer to a hold.
    ///
    /// Keep stopped covers every hold on the prompt, and is remembered for the program's retries. An allowing answer
    /// covers this hold alone, or, for a session grant or a scope entry, this session's holds for the same destination.
    mutating func resolve(_ resolution: HoldResolution, at now: HoldMoment) -> HoldReply {
        var ends = advance(to: now)
        guard let named = waiting.first(where: { $0.id == resolution.hold }) else {
            return HoldReply(result: .notWaiting, ends: ends)
        }
        guard named.choices.contains(resolution.answer.choice) else {
            return HoldReply(result: .choiceNotOffered, ends: ends)
        }
        switch resolution.answer {
        case .keepStopped:
            for hold in waiting where hold.key.sharesPrompt(with: named.key) {
                keptStops.remember(hold, at: now)
            }
            ends += end(at: now) { $0.key.sharesPrompt(with: named.key) ? .keptStopped : nil }
        case .allowOnce:
            ends += end(at: now) { $0.id == named.id ? .allowedOnce : nil }
        case let .allowForSession(grant):
            guard grant.kind == .session, grant.isLive(at: now.wall), named.first.reach.isAllowed(by: .grant(grant))
            else { return HoldReply(result: .grantDoesNotFit, ends: ends) }
            allow(.grant(grant))
            ends += end(at: now) { $0.key == named.key ? .allowedForSession(grant.id) : nil }
        case .addToScope:
            keptStops.forget { $0.sharesEntry(with: named.first.reach) }
            ends += end(at: now) { $0.key == named.key && $0.choices.contains(.addToScope) ? .addedToScope : nil }
        }
        return HoldReply(result: .taken, ends: ends)
    }

    /// Ends the holds a pause covers, as stopped: those of one actor, or of every agent and bot when `nil`. A pause
    /// leaves what the person kept stopped as it is, and so does its end.
    mutating func pause(_ actor: ActorRef?, at now: HoldMoment) -> [HoldEnd] {
        advance(to: now) + end(at: now) { $0.isPaused(by: actor) ? .stoppedByPause : nil }
    }

    /// Notes whether the app is connected. When it is not there is nobody to ask, so the default applies at once to
    /// everything that waits.
    mutating func setApp(connected: Bool, at now: HoldMoment) -> [HoldEnd] {
        let ends = advance(to: now)
        hasApp = connected
        return connected ? ends : ends + end(at: now) { .noApp($0.terms.onTimeout) }
    }

    /// The index of the hold due first by a steady reading, or `nil` if none is. Of two due together, the one that
    /// waited first.
    private func nextDue(by steady: Int64) -> Int? {
        waiting.indices.filter { waiting[$0].deadline <= steady }.min { waiting[$0].deadline < waiting[$1].deadline }
    }

    /// Ends the holds `ending` gives an ending for, then lets the prompt name the next one.
    private mutating func end(at moment: HoldMoment, _ ending: (WaitingHold) -> HoldEnding?) -> [HoldEnd] {
        var ends: [HoldEnd] = []
        waiting.removeAll { hold in
            guard let ending = ending(hold) else { return false }
            ends.append(HoldEnd(hold, ending, at: moment))
            return true
        }
        showFirst(at: moment.steady)
        return ends
    }
}

// MARK: What Keep stopped covers

public extension HoldQueue {
    /// The stop for a flow the evaluator let through, if the person kept the same program and destination stopped. The
    /// flow is given as it would be if it were held at its start.
    ///
    /// An upload is held only once it is under way, so without this every retry would send as much again before it was
    /// held. What the person let through themselves, by a rule, a grant or a scope entry, is not stopped. Nor is
    /// anything in Watch, which stops only for a pause and the person's Stop rules (`docs/decisions.md` #51).
    func keptStop(letThrough flow: HeldFlow) -> KeptStop? {
        guard !keptStops.isEmpty, !flow.reason.isPersonsWord,
              let hold = keptStops.hold(for: HoldKey(flow), at: flow.paused.steady)
        else { return nil }
        return KeptStop(hold: hold, flow: flow.flow, stopped: flow.paused)
    }

    /// Ends what the person kept stopped where a change they made in review now allows it, so that when the change ends
    /// or is undone they are asked again.
    mutating func allow(_ change: PolicyChange) {
        keptStops.forget { $0.isAllowed(by: change) }
    }

    /// Ends what the person kept stopped for a session that ended. A hold of that session waits on.
    mutating func sessionEnded(_ root: SessionRoot) {
        keptStops.forget { $0.session?.root == root }
    }

    /// How many answers of Keep stopped are remembered, at most `KeptStops.most`.
    internal var keptStopCount: Int {
        keptStops.count
    }
}

private extension ReasonCode {
    /// Whether a flow let through for this reason was let through by the person: by their rule, grant or scope entry,
    /// or by putting Sight in Watch. The score and the settings are not their word on one destination.
    var isPersonsWord: Bool {
        switch self {
        case .rule, .grant, .inScope, .watch: true
        case .scored, .noScope, .inScopeNew, .onNewFloor, .outerSession: false
        // None of these lets a flow through, so there is nothing to stop.
        case .pausedActor, .pausedAllAgents, .alwaysAsk, .never, .lockdown: true
        }
    }
}

// MARK: Following the filter

public extension HoldQueue {
    /// Takes in a request from the filter: its flow joins the hold it names, or opens it on the request's terms. One
    /// past what may wait is dropped; the filter's default then applies to it.
    mutating func follow(_ request: HoldRequest) {
        if let index = waiting.firstIndex(where: { $0.id == request.hold }) {
            waiting[index].join(request.flow.flow)
        } else if waiting.count < Self.mostWaiting {
            open(WaitingHold(id: request.hold, first: request.flow, terms: request.terms))
        }
    }

    /// Takes in the holds the filter ended.
    mutating func follow(_ ends: [HoldEnd]) {
        for end in ends {
            waiting.removeAll { $0.id == end.hold }
            showFirst(at: end.ended.steady)
        }
    }

    /// Puts a hold at the end of the queue.
    private mutating func open(_ hold: WaitingHold) {
        waiting.append(hold)
        showFirst(at: hold.first.paused.steady)
    }

    /// Starts the countdown of the hold at the head of the queue, if it has not started: the prompt names it from now.
    /// One whose cap is up at this very moment is not shown: `advance` ends it next.
    private mutating func showFirst(at steady: Int64) {
        guard let first = waiting.first, first.shown == nil, first.terms.latest > steady else { return }
        waiting[0].shown = max(steady, first.first.paused.steady)
    }
}
