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
            first,
            alsoWaiting: waiting.dropFirst().filter { $0.key.sharesPrompt(with: first.key) }.map(\.id)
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
        if let hold = keptStops.hold(for: key.retry, at: held.paused.steady) {
            return .keptStopped(hold)
        }
        let unasked = HoldTerms(settings: settings, for: held).unanswered(wasAsked: false)
        guard hasApp else { return .endsAtOnce(.noApp(unasked)) }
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
    /// Keep stopped covers every hold on the prompt, and is remembered for the program's retries. An allowing answer
    /// covers this hold alone, or, for a session grant or a scope entry, this session's holds for the same destination
    /// that offer it too. None ends what the person kept stopped at another destination.
    mutating func resolve(_ resolution: HoldResolution, at now: HoldMoment) -> HoldReply {
        var ends = advance(to: now)
        guard let named = waiting.first(where: { $0.id == resolution.hold }) else {
            return HoldReply(result: .notWaiting, ends: ends)
        }
        let choice = resolution.answer.choice
        guard named.choices.contains(choice) else {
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
            ends += end(at: now) { $0.isCovered(by: choice, to: named) ? .allowedForSession(grant.id) : nil }
        case .addToScope:
            keptStops.forget { $0.sharesEntry(with: named.first.reach) }
            ends += end(at: now) { $0.isCovered(by: choice, to: named) ? .addedToScope : nil }
        }
        return HoldReply(result: .taken, ends: ends)
    }

    /// Ends the holds a pause covers, as stopped: those of one actor, or of every agent and bot when `nil`. A pause
    /// leaves what the person kept stopped as it is, and so does its end.
    mutating func pause(_ actor: ActorRef?, at now: HoldMoment) -> [HoldEnd] {
        advance(to: now) + end(at: now) { $0.isPaused(by: actor) ? .stoppedByPause : nil }
    }

    /// Notes whether the app is connected. When it is not there is nobody to ask, so everything that waits ends at
    /// once, each as a hold nobody was asked about: what the prompt named had not had its whole countdown.
    mutating func setApp(connected: Bool, at now: HoldMoment) -> [HoldEnd] {
        let ends = advance(to: now)
        hasApp = connected
        return connected ? ends : ends + end(at: now) { .noApp($0.unanswered(at: now.steady)) }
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
    /// held. What a rule or a scope entry lets through is not stopped, and nor is anything in Watch, which stops only
    /// for a pause and the person's Stop rules (`docs/decisions.md` #51). What a grant lets through is stopped: one
    /// for this very destination ended the memory when it was given, so while the memory stands the grant is for
    /// another, such as the address this host is at.
    func keptStop(letThrough flow: HeldFlow) -> KeptStop? {
        guard !keptStops.isEmpty, !flow.isOtherAccount, !flow.reason.isPersonsWord,
              let hold = keptStops.hold(for: RetryKey(flow), at: flow.paused.steady)
        else { return nil }
        return KeptStop(hold: hold, flow: flow.flow, stopped: flow.paused)
    }

    /// Ends what the person kept stopped where a change they made anywhere but on the prompt now allows it. When that
    /// change ends or is undone, they are asked again.
    ///
    /// Whoever gives a grant tells the filter of it: review, a connection's detail strip, and any other place that
    /// gives one. A grant alone does not let a retry through (`keptStop(letThrough:)`), so without this the person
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

private extension ReasonCode {
    /// Whether a flow let through for this reason goes through whatever the person kept stopped before. It does where
    /// it was let through by their standing word: their rule or scope entry, or putting Sight in Watch. The score and
    /// the settings are not their word on one destination, and a grant is their word on its own destination only.
    var isPersonsWord: Bool {
        switch self {
        case .rule, .inScope, .watch: true
        // Another person's flow is not this person's to stop (`docs/decisions.md` #62 a).
        case .otherAccount: true
        // `destinationNotKnown` lets a flow through by a scope's setting for something new, in one that reaches
        // anywhere, so it is no word on this destination.
        case .grant, .scored, .noScope, .inScopeNew, .onNewFloor, .outerSession, .destinationNotKnown: false
        // None of these lets a flow through, so there is nothing to stop.
        case .pausedActor, .pausedAllAgents, .alwaysAsk, .never, .lockdown: true
        }
    }
}

// MARK: Following the filter

public extension HoldQueue {
    /// Takes in a request from the filter: its flow joins the hold it names, or opens it on the request's terms. One
    /// past what may wait is dropped, since the filter does not hold it either. So is another person's.
    mutating func follow(_ request: HoldRequest) {
        guard !request.flow.isOtherAccount else { return }
        if let index = waiting.firstIndex(where: { $0.id == request.hold }) {
            waiting[index].join(request.flow)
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

    /// Takes in that a held flow closed: the program gave up on it. Its hold waits on.
    mutating func follow(closed flow: ConnectionID) {
        for index in waiting.indices {
            waiting[index].leave(flow)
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
