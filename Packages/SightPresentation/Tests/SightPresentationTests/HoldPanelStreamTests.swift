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
/// panel but what it draws. An answer that allows counts exactly where the eye had a whole second to read everything as
/// it stands, where it stands. Keep stopped counts exactly where the hold and its answers were first drawn a second
/// ago, whatever changed, moved or covered it since. The line that an answer is held back is judged by the same record.
struct HoldPanelStreamTests {
    static let runs: UInt64 = 300
    static let steps = 150

    @Test func `no answer goes to a hold or a flow that was not on screen for a second`() throws {
        var counted: [HoldChoice: Int] = [:]
        var refused = 0
        var said: [HoldNotice: Int] = [:]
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
            said.merge(run.said) { $0 + $1 }
        }
        // The runs reach every answer, clicks that do not count, and every line that says why.
        for choice in HoldChoice.allCases {
            #expect(counted[choice, default: 0] > 50, "\(choice): \(counted[choice, default: 0])")
        }
        #expect(refused > 1000)
        for line in [HoldNotice.keepsChanging, .keepsChangingInStep, .moved, .movedInStep] {
            #expect(said[line, default: 0] > 20, "\(line): \(said[line, default: 0])")
        }
    }
}

/// What was on screen, and since when.
private struct Eye {
    private(set) var prompt: HoldPrompt?
    private var isInSight = true
    private var isInStep = false
    private var refusal: HoldNotice?
    /// Every moment at which the prompt was another than before, the hold's first drawing being the first.
    private var changes: [Int64] = []
    /// Whether the hold on the panel could be seen at any time.
    private var wasSeen = false
    /// Since when the hold and what stands in the answers' place have been there, and since when everything on the
    /// prompt says what it says, where it stands.
    private var still: Int64 = 0
    private var same: Int64 = 0
    /// When the panel last moved, or came back in sight, with this hold on it.
    private var disturbed: Int64?

    /// Reads the panel after something happened.
    mutating func look(at panel: HoldPanel, inSight: Bool, now: Int64) {
        var drawn: HoldPrompt?
        if case let .hold(prompt)? = panel.content {
            drawn = prompt
        }
        let isNew = drawn?.hold != prompt?.hold
        if isNew {
            changes = []
            still = now
            same = now
            disturbed = nil
        }
        if drawn != prompt {
            // A prompt that goes out of sight or comes back has another deadline, which is no change of the program's.
            if inSight == isInSight || changes.isEmpty {
                changes.append(now)
            }
            same = now
        }
        if panel.refusal != refusal {
            same = now
        }
        if panel.isAddingToScope != isInStep {
            still = now
        }
        prompt = drawn
        if inSight, !isInSight, !isNew {
            if wasSeen {
                disturb(at: now)
            } else {
                still = now
                same = now
            }
        }
        wasSeen = inSight || wasSeen && !isNew
        isInSight = inSight
        isInStep = panel.isAddingToScope
        refusal = panel.refusal
    }

    /// The panel moved, or came back in sight.
    mutating func disturb(at now: Int64) {
        guard prompt != nil else { return }
        same = now
        disturbed = now
    }

    /// An answer that could not be carried out: the panel asks again, if the hold it was for is still on it. The step
    /// for the scope may have new words.
    mutating func askedAgain(_ hold: HoldID, isStepNew: Bool = false, at now: Int64) {
        guard prompt?.hold == hold else { return }
        same = now
        still = isStepNew ? now : still
    }

    /// Whether an answer counts.
    func counts(_ choice: HoldChoice, now: Int64, isOut: Bool) -> Bool {
        guard let prompt, prompt.choices.contains(choice), isInStep == (choice == .addToScope), !isOut,
              now < prompt.deadline
        else { return false }
        let limit = now - PolicyTime.microsecondsPerSecond
        return still <= limit && (choice == .keepStopped || isInSight && same <= limit)
    }

    /// What the line above the answers has to say, if anything: that the prompt keeps changing, else that it moved or
    /// was out of sight less than two seconds ago.
    func heldBack(now: Int64, isAnswered: Bool) -> HoldNotice? {
        guard let prompt, prompt.choices != [.keepStopped], !isAnswered else { return nil }
        guard !isBusy(now: now) else { return isInStep ? .keepsChangingInStep : .keepsChanging }
        guard let disturbed, now - disturbed < 2 * PolicyTime.microsecondsPerSecond else { return nil }
        return isInStep ? .movedInStep : .moved
    }

    /// Whether the prompt keeps changing: changes with less than two seconds from each to the next, and now, go back
    /// three seconds from the last.
    private func isBusy(now: Int64) -> Bool {
        let second = PolicyTime.microsecondsPerSecond
        guard let last = changes.last, now - last < 2 * second else { return false }
        var first = last
        for change in changes.reversed() {
            guard first - change < 2 * second else { break }
            first = change
        }
        return last - first >= 3 * second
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
    /// How often the panel said each thing above its answers.
    private(set) var said: [HoldNotice: Int] = [:]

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
        case 5 ..< 9:
            bench.wait(microseconds: Int64.random(in: 0 ... 1_600_000, using: &random))
            change = bench.panel.advance(to: bench.now.steady)
        case 9:
            bench.wait(seconds: Int64.random(in: 5 ... 35, using: &random))
            change = bench.panel.advance(to: bench.now.steady) ?? bench.endDue()
        case 10: change = disturb()
        case 11: change = try pause()
        case 12: change = toggleStep()
        case 13 ..< 18: problem = try press()
        default: (change, problem) = try reply()
        }
        look()
        return problem ?? Self.incoherent(change, before, bench.panel.content) ?? misjudged()
    }

    /// The line above the answers says exactly what holds them back.
    private mutating func misjudged() -> String? {
        let line = bench.panel.heldBack
        if let line {
            said[line, default: 0] += 1
        }
        let isAnswered = eye.prompt.map { answered.contains($0.hold) } ?? false
        let right = eye.heldBack(now: bench.now.steady, isAnswered: isAnswered)
        guard line != right else { return nil }
        return "above the answers is \(String(describing: line)) and not \(String(describing: right))"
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
            eye.disturb(at: bench.now.steady)
            return bench.panel.moved(at: bench.now.steady)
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
    private mutating func press() throws -> String? {
        let isStale = Int.random(in: 0 ..< 6, using: &random) == 0
        guard let hold = isStale ? holds.randomElement(using: &random) : eye.prompt?.hold else { return nil }
        let choice: HoldChoice = bench.panel.isAddingToScope
            ? .addToScope : HoldChoice.allCases.randomElement(using: &random) ?? .keepStopped
        let now = bench.now.steady
        let isOver = answered.contains(hold)
        let counts = eye.counts(choice, now: now, isOut: out != nil || isOver) && hold == eye.prompt?.hold
        let named = try PanelBench.target(of: choice, on: eye.prompt)
        guard let answer = bench.panel.press(choice, adding: named, on: hold, at: now) else {
            refused += 1
            return counts ? "a click on \(choice) that had to count did not" : nil
        }
        guard counts, let drawn = eye.prompt else { return "a click on \(choice) counted that must not" }
        guard answer == PromptAnswer(prompt: drawn, choice: choice, adding: named) else {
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
            let isStepNew = answer.choice == .addToScope && !isKept && Bool.random(using: &random)
            eye.askedAgain(answer.prompt.hold, isStepNew: isStepNew, at: bench.now.steady)
            guard !isStepNew else { return (bench.tell(answer, .mustReadAgain), nil) }
            let change = bench.tell(answer, .refused, mustSendAgain: isKept)
            return (change, isKept ? unsaid(answer.choice) : nil)
        }
        let reply = try bench.resolve(answer)
        if reply.result == .choiceNotOffered || reply.result == .grantDoesNotFit {
            answered.remove(answer.prompt.hold)
            eye.askedAgain(answer.prompt.hold, at: bench.now.steady)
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
