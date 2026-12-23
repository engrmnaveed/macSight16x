// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain
import SightNet
import SightPolicy
@testable import SightPresentation
import Testing

/// The panel's rules over seeded random runs: flows that come, join and close, holds that end, a panel that moves and
/// goes out of sight, clicks at any moment on this hold or one that has gone, and replies that come late.
///
/// Each click is judged by a second record of what was on screen and since when (`Eye`), which shares nothing with the
/// panel but what it draws. A click that counts must be for what the eye had a whole second to read; a click on a
/// panel where nothing has changed for a second must count.
struct HoldPanelStreamTests {
    static let runs: UInt64 = 300
    static let steps = 150

    @Test func `no answer goes to a hold or a flow that was not on screen for a second`() throws {
        var counted: [HoldChoice: Int] = [:]
        var refused = 0
        for seed in 0 ..< Self.runs {
            var run = Run(seed: seed)
            for step in 0 ..< Self.steps {
                if let problem = try run.step() {
                    Issue.record("seed \(seed), step \(step): \(problem)")
                    return
                }
            }
            counted.merge(run.counted) { $0 + $1 }
            refused += run.refused
        }
        // The runs reach every answer, and clicks that do not count.
        for choice in HoldChoice.allCases {
            #expect(counted[choice, default: 0] > 50, "\(choice): \(counted[choice, default: 0])")
        }
        #expect(refused > 1000)
    }
}

/// What was on screen, and since when.
private struct Eye {
    private(set) var prompt: HoldPrompt?
    private var isInSight = true
    private var isInStep = false
    /// Since when each flow and each other hold is on the prompt.
    private var flows: [ConnectionID: Int64] = [:]
    private var others: [HoldID: Int64] = [:]
    private var choicesSince: Int64 = 0
    /// Since when nothing under the pointer moved, and since when nothing at all changed.
    private var still: Int64 = 0
    private var same: Int64 = 0

    /// Reads the panel after something happened.
    mutating func look(at panel: HoldPanel, inSight: Bool, now: Int64) {
        var drawn: HoldPrompt?
        if case let .hold(prompt)? = panel.content {
            drawn = prompt
        }
        if drawn != prompt || inSight != isInSight || panel.isAddingToScope != isInStep {
            same = now
        }
        if drawn?.hold != prompt?.hold {
            flows = [:]
            others = [:]
            choicesSince = now
            still = now
        }
        if (inSight && !isInSight) || panel.isAddingToScope != isInStep {
            still = now
        }
        if drawn?.choices != prompt?.choices {
            choicesSince = now
        }
        flows = Self.since(flows, drawn?.flows ?? [], now)
        others = Self.since(others, drawn?.alsoWaiting ?? [], now)
        prompt = drawn
        isInSight = inSight
        isInStep = panel.isAddingToScope
    }

    mutating func disturb(at now: Int64) {
        still = now
        same = now
    }

    /// An answer that could not be carried out: the panel says so, and asks again.
    mutating func askedAgain(at now: Int64) {
        same = now
    }

    /// Whether an answer may count, and whether it must.
    func judge(_ choice: HoldChoice, now: Int64, isOut: Bool) -> (may: Bool, must: Bool) {
        guard let prompt, prompt.choices.contains(choice), isInStep == (choice == .addToScope), !isOut,
              now < prompt.deadline
        else { return (false, false) }
        let limit = now - PolicyTime.microsecondsPerSecond
        var may = still <= limit
        if choice != .keepStopped {
            may = may && isInSight && choicesSince <= limit
                && flows.values.allSatisfy { $0 <= limit } && others.values.allSatisfy { $0 <= limit }
        }
        return (may, may && same <= limit)
    }

    private static func since<Key: Hashable>(_ old: [Key: Int64], _ keys: [Key], _ now: Int64) -> [Key: Int64] {
        Dictionary(keys.map { ($0, old[$0] ?? now) }) { first, _ in first }
    }
}

/// One random run.
private struct Run {
    private var random: SplitMix64
    private var bench = PanelBench()
    private var eye = Eye()
    private var flows: [ConnectionID] = []
    private var holds: [HoldID] = []
    private var out: PromptAnswer?
    private var answered: Set<HoldID> = []
    private(set) var counted: [HoldChoice: Int] = [:]
    private(set) var refused = 0

    init(seed: UInt64) {
        random = SplitMix64(seed: seed)
    }

    /// Does one thing, and gives what is wrong with what came of it, or `nil`.
    mutating func step() throws -> String? {
        let before = bench.panel.content
        var problem: String?
        var change: HoldPanel.Change?
        switch Int.random(in: 0 ..< 20, using: &random) {
        case 0 ..< 4: change = try holdFlow()
        case 4:
            guard let flow = flows.randomElement(using: &random) else { return nil }
            change = bench.close(flow)
        case 5 ..< 9: bench.wait(microseconds: Int64.random(in: 0 ... 1_600_000, using: &random))
        case 9:
            bench.wait(seconds: Int64.random(in: 5 ... 35, using: &random))
            change = bench.endDue()
        case 10: change = disturb()
        case 11: change = try pause()
        case 12: change = toggleStep()
        case 13 ..< 18: problem = press()
        default: (change, problem) = try reply()
        }
        look()
        return problem ?? Self.incoherent(change, before, bench.panel.content)
    }

    private mutating func look() {
        eye.look(at: bench.panel, inSight: bench.queue.sight == .inSight, now: bench.now.steady)
        if let hold = eye.prompt?.hold, holds.last != hold {
            holds.append(hold)
        }
    }

    private mutating func holdFlow() throws -> HoldPanel.Change? {
        let actors = try [Held.session(), Held.session(5151), Held.app()]
        let amounts: [HoldAmount] = [
            .atStart, .midFlow(alreadySent: 0, attempted: .known(5)),
            .midFlow(alreadySent: 7, attempted: .known(9000)),
            .midFlow(alreadySent: 0, attempted: .unknown(.notReported)),
        ]
        let held = try bench.hold(
            actors.randomElement(using: &random),
            to: Bool.random(using: &random) ? Held.host : "other.example",
            port: Bool.random(using: &random) ? 443 : 22,
            amount: amounts.randomElement(using: &random) ?? .atStart
        )
        flows.append(held.flow)
        return held.change
    }

    private mutating func disturb() -> HoldPanel.Change? {
        if Bool.random(using: &random) {
            bench.panel.moved(at: bench.now.steady)
            eye.disturb(at: bench.now.steady)
            return nil
        }
        return bench.setSight(bench.queue.sight == .inSight ? .outOfSight : .inSight)
    }

    private mutating func pause() throws -> HoldPanel.Change? {
        guard Int.random(in: 0 ..< 4, using: &random) == 0 else { return nil }
        let ends = try bench.queue.pause(.agent(key: Held.agent), at: bench.now)
        return bench.panel.follow(bench.queue, ends: ends, at: bench.now.steady)
    }

    private mutating func toggleStep() -> HoldPanel.Change? {
        guard let hold = eye.prompt?.hold else { return nil }
        return bench.panel.setAddingToScope(!bench.panel.isAddingToScope, on: hold, at: bench.now.steady)
    }

    /// A click on the hold on screen, or now and then on one that was there before.
    private mutating func press() -> String? {
        let isStale = Int.random(in: 0 ..< 6, using: &random) == 0
        guard let hold = isStale ? holds.randomElement(using: &random) : eye.prompt?.hold else { return nil }
        let choice: HoldChoice = bench.panel.isAddingToScope
            ? .addToScope : HoldChoice.allCases.randomElement(using: &random) ?? .keepStopped
        let now = bench.now.steady
        let isOver = answered.contains(hold)
        let verdict = eye.judge(choice, now: now, isOut: out != nil || isOver)
        let isShown = hold == eye.prompt?.hold
        let drawn = eye.prompt
        guard let answer = bench.panel.press(choice, on: hold, at: now) else {
            refused += 1
            return isShown && verdict.must ? "a click on \(choice) that had to count did not" : nil
        }
        guard isShown, verdict.may else { return "a click on \(choice) counted that must not" }
        guard answer == PromptAnswer(prompt: drawn ?? answer.prompt, choice: choice), answer.prompt.hold == hold else {
            return "the answer is not for what was drawn"
        }
        out = answer
        answered.insert(hold)
        counted[choice, default: 0] += 1
        return nil
    }

    /// What came of the answer that is out: the queue's reply, or a refusal on the way to it. Now and then a change
    /// that did not count could not be taken back.
    private mutating func reply() throws -> (HoldPanel.Change?, String?) {
        guard let answer = out else { return (nil, nil) }
        out = nil
        let isLasting = answer.choice == .allowForSession || answer.choice == .addToScope
        let isKept = isLasting && Int.random(in: 0 ..< 3, using: &random) == 0
        guard Int.random(in: 0 ..< 5, using: &random) != 0 else {
            answered.remove(answer.prompt.hold)
            eye.askedAgain(at: bench.now.steady)
            let change = bench.tell(answer, .refused, mustSendAgain: isKept)
            return (change, isKept ? unsaid(answer.choice) : nil)
        }
        let reply = try bench.resolve(answer)
        if reply.result == .choiceNotOffered || reply.result == .grantDoesNotFit {
            answered.remove(answer.prompt.hold)
            eye.askedAgain(at: bench.now.steady)
        }
        let once = reply.ends.filter { $0.ending == .allowedOnce }
        let isWithin = once.allSatisfy { end in
            end.hold == answer.prompt.hold && Set(end.flows).isSubset(of: answer.prompt.flows)
        }
        guard isWithin else { return (nil, "an Allow once let go a flow that was not drawn") }
        guard reply.result != .taken, isKept else { return (bench.tell(answer, .replied(reply)), nil) }
        let change = bench.tell(answer, .replied(reply), mustSendAgain: true)
        return (change, unsaid(answer.choice))
    }

    /// Whatever else is on the panel, it says that the change may still apply.
    private func unsaid(_ choice: HoldChoice) -> String? {
        let notice: HoldNotice = choice == .addToScope ? .scopeNotUndone : .sessionNotUndone
        let isSaid = bench.panel.refusal == notice || bench.panel.content == .notice(notice)
        return isSaid ? nil : "nothing says that a change to \(choice) could not be taken back"
    }

    /// What the window was told must be what happened to what the panel holds.
    private static func incoherent(
        _ change: HoldPanel.Change?,
        _ before: HoldPanel.Content?,
        _ after: HoldPanel.Content?
    ) -> String? {
        let isRight = switch (before, after) {
        case (nil, nil): change == nil
        case (nil, _): change == .show
        case (_, nil): change == .close
        case let (before, after): before == after ? change != .show && change != .close : change == .redraw
        }
        return isRight ? nil : "the window was told \(String(describing: change))"
    }
}
