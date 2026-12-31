// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Observation
import SightCore
import SightExplain
import SightPolicy
import SightUI

/// Feeds the hold prompt's window (C1; docs/engineering/views.md §12.14): what it draws, when it comes and goes, and
/// what VoiceOver says. The window decides nothing. It reports what macOS tells it and does what `onChange` says.
///
/// The feed has the app's own queue of holds, which follows what the filter says (`update`), and joins it with
/// `HoldPanel`, which says what a click counts for, and `HoldSight`, which says whether the prompt can be seen.
///
/// **What a hold's words may touch.** They can name the site a browser's hold is about. They are made when the prompt
/// comes, made again when it changes, and dropped with the hold. They reach the window's drawing and VoiceOver, and no
/// log, no title and no file.
@MainActor
@Observable
public final class HoldPromptFeed {
    /// The words of the prompt that is drawn, and the view's inputs made of them.
    private struct Drawn {
        let prompt: HoldPrompt
        let text: HoldText
        let content: HoldPromptContent
    }

    /// How long the window keeps the size of a prompt that has gone, and with it the clicks that were on their way.
    static let keepsHeightFor = HoldPanel.settlesAfter

    /// What the window draws, or `nil` while there is nothing to draw. The window can stand a second longer than that,
    /// clear (`keepsHeight`).
    public private(set) var shown: Shown?

    /// Told what the window is to do. A `redraw` says that something else stands in it now, or that it may take its
    /// height again. What only changes its words draws itself.
    @ObservationIgnored public var onChange: ((HoldPanel.Change) -> Void)?

    /// Told what VoiceOver is to say: once as a hold comes, once when little time is left, and a notice as it comes,
    /// which stands too short a time to be looked for. It is said and kept nowhere.
    @ObservationIgnored public var onAnnounce: ((String) -> Void)?

    /// Asked how many microseconds ago the press that is being handled was made (`HoldPressTime`). With nobody to ask,
    /// it was made as it is handled.
    @ObservationIgnored public var pressAge: (() -> Int64)?

    @ObservationIgnored private let source: any HoldPromptSource
    @ObservationIgnored private let formatter: SightFormatter
    @ObservationIgnored private let wait: @Sendable (Duration) async throws -> Void

    @ObservationIgnored private var queue: HoldQueue
    @ObservationIgnored private var panel = HoldPanel()
    @ObservationIgnored private var sight: HoldSight

    @ObservationIgnored private var drawn: Drawn?
    /// A hold no words could be made for. It is not shown, not even with a later change: part of its first second would
    /// have passed with nothing on the screen.
    @ObservationIgnored private var unworded: HoldID?
    @ObservationIgnored private var told = HoldTold()
    @ObservationIgnored private var isWindowUp = false
    @ObservationIgnored private var keepsHeightUntil: Int64?
    /// The steady reading `shown` was made at.
    @ObservationIgnored private var lastDrawn: Int64 = 0
    @ObservationIgnored private var timer: Task<Void, Never>?
    /// From the press that counted until the panel has taken in its result.
    @ObservationIgnored private(set) var answering: Task<Void, Never>?

    private static var log: SightLog {
        SightLog(.presentation)
    }

    /// Makes a feed that shows nothing until `start`.
    ///
    /// - Parameters:
    ///   - queue: The holds that wait already. From here on the feed has the queue.
    ///   - visibility: Whether the displays and the person's session let anything be seen.
    ///   - source: Where words are made and answers are carried out.
    ///   - formatter: Writes the countdown.
    ///   - wait: Waits until there is something to do. Tests pass their own.
    public init(
        queue: HoldQueue,
        visibility: MeterVisibility = MeterVisibility(),
        source: any HoldPromptSource,
        formatter: SightFormatter,
        wait: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.queue = queue
        self.source = source
        self.formatter = formatter
        self.wait = wait
        sight = HoldSight(visibility)
    }

    /// Whether the window keeps the height it has, though less stands in it: for a second after a prompt has gone. A
    /// click that was on its way to an answer then lands on the window, where nothing takes it, and not on what is
    /// beneath. The window is clear there.
    public var keepsHeight: Bool {
        keepsHeightUntil != nil
    }

    /// What the view's controls call.
    public var actions: HoldPromptActions {
        HoldPromptActions(
            answer: { [weak self] in self?.press($0, on: $1) },
            setAddingToScope: { [weak self] in self?.setAddingToScope($0, on: $1) },
            pause: { [weak self] in self?.pause($0) }
        )
    }
}

// MARK: - What happens to the holds

public extension HoldPromptFeed {
    /// Shows what waits, once `onChange` and `onAnnounce` are set.
    func start() {
        look()
    }

    /// Takes in something that happened to the holds: a message of the filter, or in demo mode what the filter would
    /// have done.
    ///
    /// - Parameter change: Changes the queue at a moment, and gives the holds that ended by it.
    func update(_ change: (inout HoldQueue, HoldMoment) -> [HoldEnd]) {
        let now = source.now
        let ends = change(&queue, now)
        _ = panel.follow(queue, ends: ends, at: now.steady)
        _ = panel.advance(to: now.steady)
        settle(at: now)
    }

    /// Takes in that what the words are made of has changed, though the prompt has not: the session's root has exited,
    /// or the policy is compiled with something else. Where they say something else now, the answers that allow wait
    /// again.
    func factsChanged() {
        guard let before = drawn else { return }
        let now = source.now
        drawn = nil
        drawn = words(of: before.prompt)
        if drawn?.text != before.text {
            panel.reworded(at: now.steady)
        }
        settle(at: now)
    }

    /// Takes in that a change which could not be taken back has been since, everywhere (`HoldPanel.undone`).
    func changeUndone() {
        let now = source.now
        _ = panel.undone()
        settle(at: now)
    }

    /// Takes in the time alone, when `nextLook` comes.
    internal func look() {
        update { queue, now in queue.advance(to: now) }
    }
}

// MARK: - What macOS says of the window

public extension HoldPromptFeed {
    /// The window came on screen, at a frame.
    func windowCame(at frame: CGRect) {
        sight.opened(at: frame)
        followSight()
    }

    /// Whether something waits to be on the screen before a second of the person's starts.
    var awaitsDrawing: Bool {
        panel.awaitsDrawing
    }

    /// The window has drawn all that `shown` says. Until it says so, no answer counts that waits for what is new.
    func windowDrew() {
        panel.drew(at: source.now.steady)
    }

    /// The window stands at a frame, wherever it was before.
    func windowStands(at frame: CGRect) {
        guard sight.stands(at: frame) else { return }
        moved()
    }

    /// The displays changed, and the window stands at a frame since. That counts as a move wherever it stands: what is
    /// under the pointer can be another thing.
    func displaysChanged(windowAt frame: CGRect) {
        _ = sight.stands(at: frame)
        moved()
    }

    /// Whether macOS says that any part of the window can be seen.
    func windowIsSeen(_ isSeen: Bool) {
        sight.isSeen(isSeen)
        followSight()
    }

    /// Whether the displays are awake, with the person's session on them.
    func visibilityChanged(_ visibility: MeterVisibility) {
        sight.visibility = visibility
        followSight()
    }

    private func moved() {
        let now = source.now
        _ = panel.moved(at: now.steady)
        settle(at: now)
    }

    /// Tells the queue whether the prompt can be seen, where that has changed.
    private func followSight() {
        let prompt = sight.prompt
        guard queue.sight != prompt else { return }
        update { queue, now in queue.setSight(prompt, at: now) }
    }
}

// MARK: - What the person does

private extension HoldPromptFeed {
    /// A press on an answer. An Add to scope says what its step named as it was drawn, so that it adds that or nothing.
    func press(_ answer: HoldPromptContent.Answer, on hold: HoldID) {
        guard let drawn, drawn.prompt.hold == hold else { return }
        let now = source.now
        let target = answer == .addToScope ? drawn.text.scopeStep?.target : nil
        let made = whenMade(at: now)
        guard let given = panel.press(answer.choice, adding: target, on: hold, made: made, at: now.steady) else {
            return
        }
        settle(at: now)
        answering = Task {
            await carryOut(given, at: now)
            answering = nil
        }
    }

    func carryOut(_ answer: PromptAnswer, at moment: HoldMoment) async {
        let result = await source.carryOut(answer, at: moment)
        if result.outcome == .mustReadAgain {
            // The step has to say what an entry would be for now.
            drawn = nil
        }
        let now = source.now
        _ = panel.answered(answer, result, queue, at: now.steady)
        settle(at: now)
    }

    func setAddingToScope(_ isAdding: Bool, on hold: HoldID) {
        let now = source.now
        _ = panel.setAddingToScope(isAdding, on: hold)
        settle(at: now)
    }

    func pause(_ hold: HoldID) {
        let now = source.now
        guard let actor = panel.pressPause(on: hold, made: whenMade(at: now)) else { return }
        source.pause(actor, at: now)
    }

    /// The steady reading at which the press that is handled now was made. Never later than now.
    func whenMade(at now: HoldMoment) -> Int64 {
        now.steady - max(0, pressAge?() ?? 0)
    }
}

// MARK: - Drawing it

extension HoldPromptFeed {
    /// The steady reading at which there is something to do with nothing else happening, or `nil`: a hold ends, a line
    /// or a notice goes, the window may go, or the countdown has a new second.
    var nextLook: Int64? {
        [queue.nextDeadline, panel.nextMoment, keepsHeightUntil, nextSecond].compactMap(\.self).min()
    }

    /// When the countdown reads a second less, while it can be read.
    private var nextSecond: Int64? {
        guard queue.sight == .inSight, let drawn else { return nil }
        let left = drawn.prompt.deadline.since(lastDrawn)
        guard left > 0 else { return nil }
        let second = PolicyTime.microsecondsPerSecond
        return drawn.prompt.deadline - (left - 1) / second * second
    }

    /// Draws what the panel holds at a moment, and says what follows from it: the window's change, what VoiceOver says
    /// and when to look again.
    private func settle(at now: HoldMoment) {
        let before = shown
        let after = content(at: now)
        if after != before {
            shown = after
        }
        let change = windowChange(from: before, to: after, at: now.steady)
        let words = announcement(from: before, at: now.steady)
        lastDrawn = now.steady
        schedule(from: now.steady)
        if let words {
            onAnnounce?(words)
        }
        // Last, since a window that comes says at once where it stands.
        guard let change else { return }
        onChange?(change)
        if change == .close {
            // No window is covered any more, so the next prompt could be seen.
            sight.closed()
            followSight()
        }
    }

    private func content(at now: HoldMoment) -> Shown? {
        switch panel.content {
        case nil:
            drawn = nil
            return nil
        case let .notice(notice):
            drawn = nil
            return .notice(ActivityCellText(notice.sentence))
        case let .hold(prompt):
            drawn = words(of: prompt)
            guard let drawn else { return nil }
            let countdown = Sentence.holdCountdown(prompt, at: now.steady, formatter: formatter)
            return .hold(drawn.content, HoldPromptState(
                countdown: ActivityCellText(countdown, style: .caption),
                heldBack: panel.heldBack.map { ActivityCellText($0.sentence, style: .caption) },
                isAddingToScope: panel.isAddingToScope,
                lines: panel.lines.map { ActivityCellText($0.sentence) }
            ))
        }
    }

    /// The words of a prompt: those that are drawn, where they are of this very prompt, or new ones. `nil` where none
    /// can be made. The hold is then not shown. It ends by itself, and what is left for review says what it was.
    private func words(of prompt: HoldPrompt) -> Drawn? {
        if let drawn, drawn.prompt == prompt {
            return drawn
        }
        guard unworded != prompt.hold else { return nil }
        guard let text = source.words(of: prompt) else {
            unworded = prompt.hold
            Self.log.error("A hold is not shown: no words could be made for its prompt")
            return nil
        }
        return Drawn(prompt: prompt, text: text, content: HoldPromptContent(text))
    }

    /// What the window is to do. It comes with something to draw. Once a prompt has gone it keeps its height for a
    /// second, whether a notice stands in its place or nothing does, and it goes only then.
    private func windowChange(from before: Shown?, to after: Shown?, at now: Int64) -> HoldPanel.Change? {
        let isOther = before.map(\.isHold) != after.map(\.isHold)
        switch after {
        case .hold: keepsHeightUntil = nil
        case nil where before != nil: keepsHeightUntil = now.addingCapped(Self.keepsHeightFor)
        case .notice where before?.isHold == true: keepsHeightUntil = now.addingCapped(Self.keepsHeightFor)
        case .notice, nil: break
        }
        let mayShrink = keepsHeightUntil.map { now >= $0 } ?? false
        if mayShrink {
            keepsHeightUntil = nil
        }
        if after == nil, mayShrink {
            isWindowUp = false
            return .close
        }
        guard isWindowUp || after == nil else {
            isWindowUp = true
            return .show
        }
        return isOther || mayShrink ? .redraw : nil
    }

    private func schedule(from now: Int64) {
        timer?.cancel()
        timer = nextLook.map { next in
            let time = Duration.microseconds(max(0, next.since(now)))
            return Task { [weak self, wait] in
                try? await wait(time)
                guard !Task.isCancelled else { return }
                self?.look()
            }
        }
    }
}

// MARK: - What VoiceOver says

private extension HoldPromptFeed {
    /// What there is to say now, or `nil`: a notice as it comes, and of a hold that can be seen what `HoldTold` says.
    func announcement(from before: Shown?, at now: Int64) -> String? {
        switch shown {
        case nil:
            return nil
        case let .notice(words):
            return shown == before ? nil : words.spoken
        case let .hold(content, state):
            guard queue.sight == .inSight, let drawn else { return nil }
            return told.words(for: drawn.prompt, content, state, at: now)
        }
    }
}
