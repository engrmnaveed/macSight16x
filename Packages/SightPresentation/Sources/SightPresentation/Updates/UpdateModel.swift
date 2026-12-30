// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain

/// What Sight knows about its own updates, and what it does next (M6-02, `docs/engineering/views.md` §19).
///
/// It has no updater, no window and no clock. The app reports what happened (`Event`) and carries out the steps it gets
/// back, in their order (`Step`). So every rule here is tested without a network or a screen:
/// - **The updater starts only after the person was told** what a check sends: at a launch after the first run was
///   left, when it is left, or by a press in Settings, where the sentence stands beside the button. Never by a clock.
///   In demo mode, in a test, in a copy built from source and in one that was not moved to Applications it never
///   starts.
/// - **No window opens by itself.** A daily check that finds a newer version remembers it and puts it off, and the
///   lines in Settings, the menus and Glance say so (`UpdateModel+Lines.swift`). The window opens by a press, and asks
///   afresh.
/// - **Nothing is fetched before the person agrees,** and nothing at all where the account may not replace the app.
/// - **An update that nobody agreed to is never installed,** also when the updater has it ready.
/// - **An old list of versions is no answer.** One whose newest release is older than what an earlier list named takes
///   back nothing that is known, and nothing in it is offered.
public struct UpdateModel: Sendable, Hashable {
    /// What the updater is at.
    public enum Session: Sendable, Hashable {
        /// Nothing. It can be asked.
        case none
        /// It waits for the list of versions.
        case checking
        /// It has a newer release and waits for the person, who has it in the window.
        case offered(UpdateOffer)
        /// It fetches or installs the release the person agreed to.
        case working(UpdateRelease, UpdateStage)
        /// It has its answer, and has not said yet that it is done.
        case ending
    }

    /// What the update window shows.
    public enum Window: Sendable, Hashable {
        /// What the updater is at.
        case live
        /// The last answer: that nothing newer was found, that something was, or that what was can't be installed here.
        case answered
        /// What went wrong, and with which release where one was being fetched.
        ///
        /// A window left open with an answer or a fault follows the next daily check, whether that one gets an answer
        /// or fails.
        case fault(UpdateFault, UpdateRelease?)
    }

    /// What this copy is and where it runs.
    public let setup: UpdateSetup

    /// Whether the first run was left, or counts as left.
    public private(set) var isTold: Bool

    /// Whether Sight checks by itself, once a day.
    public private(set) var isAutomatic: Bool

    /// Whether the updater was started in this run of the app.
    public private(set) var isStarted = false

    /// The last answer the list of versions gave, in this run or an earlier one.
    public private(set) var answer: UpdateAnswer?

    /// The newest release that a signed list has named, in this run or an earlier one.
    private(set) var listed: UpdateRelease?

    /// What went wrong with the last check or update, until the next answer comes.
    public private(set) var fault: UpdateFault?

    /// What the updater is at.
    public private(set) var session = Session.none

    /// What the update window shows, or `nil` while it is closed.
    public private(set) var window: Window?

    /// When the offer in the window last came before the person, or `nil` while it has not. Without an offer it says
    /// nothing.
    private(set) var offerShownAt: Date?

    /// Whether everything about updates has to end because Sight is about to be removed. Presses do nothing then.
    public private(set) var isStopped = false

    /// Whether the updater is to be started when updates go on again: it was let go, or was asked for meanwhile.
    private(set) var startsAgain = false

    /// Whether the person asked for a check that waits until the updater is done with the last one.
    private(set) var isWaiting = false

    /// Whether the person pressed "Check now" and the answer is to be said, since nothing in Settings moves the focus
    /// to it. A window that is asked for meanwhile says it instead.
    private(set) var isAskedInSettings = false

    /// Makes the model of a run of the app. `isTold` is whether the first run was left in an earlier run, or counts as
    /// left; `answer` is what an earlier run kept.
    public init(setup: UpdateSetup, isTold: Bool, isAutomatic: Bool, answer: UpdateAnswer?) {
        self.setup = setup
        self.isTold = isTold
        self.isAutomatic = isAutomatic
        self.answer = answer
        listed = answer?.listed
    }

    /// Takes one event, and returns the steps to carry out, in this order.
    public mutating func handle(_ event: Event) -> [Step] {
        guard setup.mayAsk else { return [] }
        switch event {
        case .launched:
            return isTold && isAutomatic && !isStopped ? start() : []
        case .told:
            isTold = true
            return isAutomatic ? start() : []
        case let .turned(automatic):
            return set(automatic) + (automatic ? start() : [])
        case let .chosen(automatic):
            return set(automatic)
        case .stopped:
            return stopped()
        case .resumed:
            return resumed()
        case let .updater(report):
            let wasChecking = session == .checking
            return handle(report) + (wasChecking && session != .checking ? sayAnswer() : [])
        case .pressedCheckNow, .pressedUpdate, .showedOffer, .agreed, .closedWindow, .pressedDownloadPage:
            return isStopped ? [] : pressed(event)
        }
    }

    private mutating func pressed(_ event: Event) -> [Step] {
        switch event {
        case .pressedCheckNow:
            let steps = start() + ask()
            isAskedInSettings = session == .checking || isWaiting
            return steps
        case .pressedUpdate:
            window = .live
            isAskedInSettings = false
            return start() + [.showWindow] + ask()
        case let .showedOffer(date):
            offerShownAt = date
            return []
        case let .agreed(mayReplace, date):
            return agreed(mayReplace: mayReplace, date: date)
        case .closedWindow:
            return closedWindow()
        case .pressedDownloadPage:
            return [.openDownloadPage]
        case .launched, .told, .turned, .chosen, .stopped, .resumed, .updater:
            return []
        }
    }

    private mutating func handle(_ report: Report) -> [Step] {
        switch report {
        case .began:
            session = session == .none && isStarted ? .checking : session
            return []
        case let .read(newest, isSigned):
            read(newest, isSigned: isSigned)
            return []
        case let .nothingNewer(date):
            return nothingNewer(date: date)
        case let .outOfReach(release, obstacle, date):
            return outOfReach(release, obstacle, date: date)
        case let .found(offer, date):
            return found(offer, date: date)
        case let .failed(fault):
            failed(fault)
            return []
        case let .progressed(stage):
            progressed(to: stage)
            return []
        case .ready:
            return ready()
        case .ended:
            return ended()
        }
    }

    // MARK: - Starting and asking

    /// Starts the updater, once. While everything has to end it is started when updates go on.
    private mutating func start() -> [Step] {
        guard !isStopped else {
            startsAgain = true
            return []
        }
        guard !isStarted else { return [] }
        isStarted = true
        return [.start]
    }

    /// Has the one choice there is stored at once, wherever it was made. It starts nothing.
    private mutating func set(_ automatic: Bool) -> [Step] {
        let isChanged = automatic != isAutomatic
        isAutomatic = automatic
        return isChanged ? [.setAutomatic(automatic)] : []
    }

    /// Asks the list of versions, unless a check is under way whose answer will do. While the updater ends the last
    /// check it takes no new one, so the question waits.
    private mutating func ask() -> [Step] {
        switch session {
        case .none:
            session = .checking
            return [.check]
        case .ending:
            isWaiting = true
            return []
        case .checking, .offered, .working:
            return []
        }
    }

    /// The check has ended. Has its answer said, once, where the person waits for it in Settings.
    private mutating func sayAnswer() -> [Step] {
        guard isAskedInSettings else { return [] }
        isAskedInSettings = false
        return [.sayAnswer]
    }

    // MARK: - The updater's answers

    /// The updater has read a list. An old one ends the check here, so whatever the updater then makes of it comes too
    /// late: an answer changes nothing, and a release that was found is left. One that names no release is older than
    /// any that does. One that is not signed is not remembered, or it could have every signed one after it refused.
    private mutating func read(_ newest: UpdateRelease?, isSigned: Bool) {
        guard session == .checking else { return }
        guard (newest?.build ?? 0) >= (listed?.build ?? 0) else { return failed(.noAnswer) }
        listed = isSigned ? newest : listed
    }

    private mutating func nothingNewer(date: Date) -> [Step] {
        guard session == .checking else { return [] }
        return end(with: record(date: date, newest: setup.running))
    }

    /// The record of an answer that came now, with what the lists have named so far.
    private func record(date: Date, newest: UpdateRelease, beyond: UpdateOutOfReach? = nil) -> UpdateAnswer {
        UpdateAnswer(date: date, newest: newest, beyond: beyond, listed: listed)
    }

    private mutating func outOfReach(_ release: UpdateRelease, _ obstacle: UpdateObstacle, date: Date) -> [Step] {
        guard release.isNewer(than: setup.running) else { return nothingNewer(date: date) }
        guard session == .checking else { return [] }
        return end(with: record(date: date, newest: setup.running, beyond: notice(of: release, obstacle)))
    }

    private func notice(of release: UpdateRelease, _ obstacle: UpdateObstacle) -> UpdateOutOfReach {
        UpdateOutOfReach(release, obstacle, running: setup.running, on: setup.macOS)
    }

    private mutating func found(_ offer: UpdateOffer, date: Date) -> [Step] {
        guard session == .checking else { return [Self.leaving(offer)] }
        let beyond = offer.beyond.map { notice(of: $0, .notSaid) }
        guard offer.release.isNewer(than: setup.running) else {
            return end(with: record(date: date, newest: setup.running, beyond: beyond)) + [Self.leaving(offer)]
        }
        let found = record(date: date, newest: offer.release, beyond: beyond)
        guard window == .live else { return end(with: found) + [Self.leaving(offer)] }
        session = .offered(offer)
        offerShownAt = nil
        answer = found
        fault = nil
        return [.keep(found)]
    }

    /// Leaves a release that was found, so that it is not installed. One that is ready would be when Sight quits,
    /// unless it is given up.
    private static func leaving(_ offer: UpdateOffer) -> Step {
        offer.isReady ? .abandon : .putOff
    }

    /// The check has its answer, and the updater is to end it. A window that is open shows the answer.
    private mutating func end(with answer: UpdateAnswer) -> [Step] {
        session = .ending
        self.answer = answer
        fault = nil
        window = window == nil ? nil : .answered
        return [.keep(answer)]
    }

    private mutating func failed(_ fault: UpdateFault) {
        let release: UpdateRelease?
        switch session {
        case .none, .ending: return
        case .checking: release = nil
        case let .offered(offer): release = offer.release
        case let .working(working, _): release = working
        }
        session = .ending
        self.fault = fault
        window = window == nil ? nil : .fault(fault, release)
    }

    // MARK: - The update itself

    private mutating func progressed(to stage: UpdateStage) {
        guard case let .working(release, _) = session else { return }
        session = .working(release, stage)
    }

    private mutating func agreed(mayReplace: Bool, date: Date) -> [Step] {
        guard case let .offered(offer) = session, isArmed(at: date) else { return [] }
        guard mayReplace else {
            failed(.accountMayNotReplace)
            return [Self.leaving(offer)]
        }
        guard !offer.isReady else {
            session = .working(offer.release, .installing)
            return [.installAndReopen]
        }
        session = .working(offer.release, .downloading(received: 0, expected: nil))
        return [.download]
    }

    private mutating func ready() -> [Step] {
        guard case let .working(release, _) = session else { return [.abandon] }
        guard !isStopped else {
            session = .ending
            return [.abandon]
        }
        session = .working(release, .installing)
        return [.installAndReopen]
    }

    private mutating func closedWindow() -> [Step] {
        guard let shown = window else { return [] }
        window = nil
        // A question of the window's own is not asked any more. One from Settings is.
        isWaiting = isWaiting && isAskedInSettings
        guard shown == .live else { return [.closeWindow] }
        switch session {
        case let .offered(offer):
            session = .ending
            return [.closeWindow, Self.leaving(offer)]
        case .working(_, .downloading):
            session = .ending
            return [.closeWindow, .cancel]
        case .none, .checking, .working, .ending:
            return [.closeWindow]
        }
    }

    private mutating func ended() -> [Step] {
        switch session {
        case .checking, .offered: failed(.noAnswer)
        case .working: failed(.installFailed)
        case .none, .ending: break
        }
        session = .none
        guard !isStopped else { return letGo() }
        guard isWaiting else { return [] }
        isWaiting = false
        return ask()
    }
}

/// Ending everything for an uninstall, and going on where Sight stays.
private extension UpdateModel {
    /// Ends what is under way, each stage in its own way, and lets the updater go once nothing is. An update that is
    /// being installed cannot be cancelled: then nothing changes, and `isStopped` stays false.
    mutating func stopped() -> [Step] {
        guard !isStopped, uninstallStage != .beingInstalled else { return [] }
        isStopped = true
        isWaiting = false
        isAskedInSettings = false
        let closing: [Step] = window == nil ? [] : [.closeWindow]
        window = nil
        switch session {
        case .none, .checking:
            return closing + letGo()
        case let .offered(offer):
            session = .ending
            return closing + [Self.leaving(offer)]
        case .working(_, .downloading):
            session = .ending
            return closing + [.cancel]
        case .working, .ending:
            // Unpacking has no way back: `ready` or `ended` comes, and is answered then.
            return closing
        }
    }

    mutating func letGo() -> [Step] {
        session = .none
        guard isStarted else { return [] }
        isStarted = false
        startsAgain = true
        return [.stop]
    }

    mutating func resumed() -> [Step] {
        guard isStopped else { return [] }
        isStopped = false
        guard startsAgain else { return [] }
        startsAgain = false
        return start()
    }
}
