// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
@testable import SightPresentation

/// The model of updates joined with a made-up updater that takes only what a real one takes, and when it takes it.
///
/// It is the contract between the two, written down: whatever wraps the update library has to keep it too. Each step
/// the updater could not have taken, and each rule about the person that a step breaks, is a fault.
struct UpdateWorld: Hashable {
    /// What the made-up updater is at.
    enum Updater: Hashable, CaseIterable {
        case notStarted
        case idle
        case checking
        /// It has read a list of versions, and has yet to say what came of the check.
        case hasRead
        /// It found a release and waits for `putOff` or `download`.
        case waitsForAnswer
        /// It found a release that is ready since an earlier run, and waits for `installAndReopen` or `abandon`. Put
        /// off, it would be installed when Sight quits.
        case foundReady
        case downloading
        case unpacking
        /// It has the release unpacked and waits for `installAndReopen` or `abandon`.
        case waitsToInstall
        case installing
        /// It is done, and has yet to say so.
        case ending
    }

    /// One thing that can happen next, with what the updater is at after it.
    struct Move: Hashable {
        let event: UpdateModel.Event?
        let updater: Updater
    }

    private(set) var model: UpdateModel
    private(set) var updater = Updater.notStarted

    /// Whether the last answer was a newer release that this Mac can't take.
    private(set) var isOutOfReach = false

    /// The newest release that a list has named.
    private var named: UpdateRelease?

    /// Whether the list that this check read is older than one before it, until the updater is done with the check.
    private var isOld = false

    /// Whether the offer in the window was there long enough to be read.
    private(set) var isRead = false

    /// Whether the person agreed to the release that the updater is at, and did not stop it since.
    private(set) var hasAgreed = false

    /// Whether the person pressed "Check now" in Settings and waits there for the answer: they asked for no window
    /// since, and nothing ended the check for an uninstall.
    private(set) var isOwedAnAnswer = false

    /// Whether the updater has to run once updates go on again: it was let go for the uninstall, or the person did
    /// something meanwhile that starts it.
    private var isOwedAStart = false

    private var wasLaunched = false

    init(_ model: UpdateModel) {
        self.model = model
        isOutOfReach = model.answer?.beyond != nil
        named = model.answer?.listed
    }

    // MARK: - What can happen

    /// Everything that can happen next: what the person can press where it is shown, what an uninstall asks for, and
    /// what the updater can do.
    var moves: [Move] {
        (wasLaunched ? personsEvents + uninstallsEvents : [.launched]).map { Move(event: $0, updater: updater) }
            + updatersMoves
    }

    private var personsEvents: [UpdateModel.Event] {
        var events: [UpdateModel.Event] = [.pressedCheckNow, .turned(isAutomatic: true), .turned(isAutomatic: false)]
        if !model.isTold {
            events += [.told, .chosen(isAutomatic: true), .chosen(isAutomatic: false)]
        }
        let actions = UpdateFixtures.offered(by: model)
        // A press that was under way when the uninstall began comes after it.
        if !actions.isDisjoint(with: [.update, .tryAgain]) || model.isStopped {
            events.append(.pressedUpdate)
        }
        if actions.contains(.updateAndReopen) {
            events += [.sawOffer, .readOffer, .agreed(mayReplace: true), .agreed(mayReplace: false)]
        }
        if actions.contains(.openDownloadPage) {
            events.append(.pressedDownloadPage)
        }
        return events + (model.window == nil ? [] : [.closedWindow])
    }

    private var uninstallsEvents: [UpdateModel.Event] {
        [model.isStopped ? .resumed : .stopped]
    }

    private var updatersMoves: [Move] {
        switch updater {
        case .notStarted, .waitsForAnswer, .foundReady, .waitsToInstall:
            []
        case .idle:
            model.isAutomatic ? [Move(event: .began, updater: .checking)] : []
        case .checking:
            [
                Move(event: .read(UpdateFixtures.next), updater: .hasRead),
                Move(event: .read(UpdateFixtures.running), updater: .hasRead),
                // One that is ready since an earlier run is found without a list.
                Move(event: .found(UpdateFixtures.readyOffer, date: UpdateFixtures.now), updater: .foundReady),
                Move(event: .found(Self.readyNotNewer, date: UpdateFixtures.now), updater: .foundReady),
                Move(event: .failed(.noAnswer), updater: .ending),
                Move(event: .failed(.listNotSigned), updater: .ending),
                Move(event: .ended, updater: .idle),
            ]
        case .hasRead:
            [
                Move(event: .nothingNewer(date: UpdateFixtures.now), updater: .ending),
                Move(event: Self.outOfReach, updater: .ending),
                Move(event: .found(UpdateFixtures.offer, date: UpdateFixtures.now), updater: .waitsForAnswer),
                Move(event: .found(Self.notNewer, date: UpdateFixtures.now), updater: .waitsForAnswer),
                Move(event: .failed(.noAnswer), updater: .ending),
                Move(event: .ended, updater: .idle),
            ]
        case .downloading:
            [
                Move(event: .progressed(.downloading(received: 1, expected: 2)), updater: .downloading),
                Move(event: .progressed(.unpacking), updater: .unpacking),
                // The download is whole, and the word about it is still on its way.
                Move(event: nil, updater: .unpacking),
                Move(event: .failed(.downloadFailed), updater: .ending),
                Move(event: .ended, updater: .idle),
            ]
        case .unpacking:
            [
                Move(event: .progressed(.unpacking), updater: .unpacking),
                Move(event: .ready, updater: .waitsToInstall),
                Move(event: .failed(.downloadNotSigned), updater: .ending),
                Move(event: .ended, updater: .idle),
            ]
        case .installing:
            [
                Move(event: .progressed(.installing), updater: .installing),
                Move(event: .failed(.installFailed), updater: .ending),
                Move(event: .ended, updater: .idle),
            ]
        case .ending:
            [Move(event: .ended, updater: .idle)]
        }
    }

    private static let outOfReach = UpdateModel.Event.outOfReach(
        UpdateFixtures.next, UpdateFixtures.obstacle, date: UpdateFixtures.now
    )
    private static let notNewer = UpdateOffer(release: UpdateFixtures.running, notes: UpdateFixtures.notes)
    private static let readyNotNewer = UpdateOffer(
        release: UpdateFixtures.running, notes: UpdateFixtures.notes, isReady: true
    )

    // MARK: - Making it happen

    /// Makes one move, and returns the steps the model gave with every rule that was broken.
    mutating func make(_ move: Move) -> (steps: [UpdateModel.Step], faults: [String]) {
        updater = move.updater
        guard let event = move.event else { return ([], []) }
        let before = self
        note(event)
        noteWhoWaits(for: event)
        let isAwaited = isOwedAnAnswer
        let steps = model.handle(event)
        var faults = steps.contains(.sayAnswer) && !isAwaited ? ["an answer that nobody waits for"] : []
        faults += steps.flatMap { step in
            [take(step)].compactMap(\.self) + before.rulesBroken(by: step, at: event)
        }
        faults += restFaults
        if isOld, model.answer != before.model.answer || steps.contains(where: Self.isKeep) {
            faults.append("an old list that changes what is known")
        }
        isOld = isOld && ![.idle, .notStarted].contains(updater)
        if case .agreed = event, (model != before.model) != before.isRead {
            faults.append(before.isRead ? "a press that does nothing" : "a press on what nobody can have read")
        }
        // One that was still ending what it was at was never let go, and just goes on.
        isOwedAStart = isOwedAStart && event != .resumed
        return (steps, faults.map { "\($0): \(event) in \(before.model), steps \(steps)" })
    }

    /// Remembers what the rules ask about later.
    private mutating func note(_ event: UpdateModel.Event) {
        wasLaunched = wasLaunched || event == .launched
        isOwedAStart = isOwedAStart || (model.isStopped && startsWhenTold(event))
        hasAgreed = (hasAgreed && ![.began, .ended].contains(event)) || (isRead && event == .agreed(mayReplace: true))
        isRead = switch event {
        case .readOffer: true
        case .showedOffer, .updater(.found): false
        default: isRead
        }
        if case let .updater(.read(newest?, _)) = event {
            isOld = named?.isNewer(than: newest) == true
            named = isOld ? named : newest
        }
        isOutOfReach = isOld ? isOutOfReach : Self.saysOutOfReach(event) ?? isOutOfReach
        isOwedAStart = isOwedAStart || (model.isStopped && Self.startsByPress(event))
    }

    private static func isKeep(_ step: UpdateModel.Step) -> Bool {
        guard case .keep = step else { return false }
        return true
    }

    /// Notes a press of "Check now" that a check answers, and what ends the wait for it.
    private mutating func noteWhoWaits(for event: UpdateModel.Event) {
        switch (event, model.session) {
        case (.pressedCheckNow, .none), (.pressedCheckNow, .checking), (.pressedCheckNow, .ending):
            isOwedAnAnswer = isOwedAnAnswer || !model.isStopped
        case (.pressedUpdate, _), (.stopped, _): isOwedAnAnswer = false
        default: break
        }
    }

    /// Whether an answer says that a newer release is out which this Mac can't take, or `nil` for what is no answer.
    private static func saysOutOfReach(_ event: UpdateModel.Event) -> Bool? {
        switch event {
        case .updater(.outOfReach): true
        case .updater(.nothingNewer), .updater(.found): false
        default: nil
        }
    }

    /// The updater takes a step. Returns what is wrong when it cannot.
    private mutating func take(_ step: UpdateModel.Step) -> String? {
        switch (step, updater) {
        case (.start, .notStarted): (updater, isOwedAStart) = (.idle, false)
        case (.stop, .idle), (.stop, .checking), (.stop, .hasRead): (updater, isOwedAStart) = (.notStarted, true)
        case (.check, .idle): (updater, hasAgreed, isOld) = (.checking, false, false)
        case (.putOff, .waitsForAnswer), (.abandon, .waitsToInstall), (.abandon, .foundReady): updater = .ending
        case (.download, .waitsForAnswer) where hasAgreed: updater = .downloading
        case (.cancel, .downloading): (updater, hasAgreed) = (.ending, false)
        // Too late: the updater goes on to `ready`, and has to be told there.
        case (.cancel, .unpacking): hasAgreed = false
        case (.installAndReopen, .waitsToInstall) where hasAgreed, (.installAndReopen, .foundReady) where hasAgreed:
            updater = .installing
        case (.setAutomatic, _), (.keep, _), (.showWindow, _), (.closeWindow, _), (.openDownloadPage, _),
             (.sayAnswer, _):
            isOwedAnAnswer = isOwedAnAnswer && step != .sayAnswer
        default: return "the updater cannot take \(step) while it is at \(updater)"
        }
        return nil
    }

    /// The person's act in Settings that starts the updater whatever stood there: the switch turned on, beside the
    /// sentence about what a check sends.
    private static func startsByPress(_ event: UpdateModel.Event) -> Bool {
        event == .turned(isAutomatic: true)
    }

    /// "Done" on the last screen of the first run starts it too, but only where the switch there stands at on.
    private func startsWhenTold(_ event: UpdateModel.Event) -> Bool {
        event == .told && model.isAutomatic
    }

    /// The rules about the person: what each step needs them to have done, seen from the moment before it.
    private func rulesBroken(by step: UpdateModel.Step, at event: UpdateModel.Event) -> [String] {
        let isPressInSettings = [.pressedCheckNow, .turned(isAutomatic: true), .pressedUpdate].contains(event)
        let isYes = event == .agreed(mayReplace: true) && isRead
        let isAllowed = switch step {
        case .start:
            model.setup.mayAsk && (event == .resumed ? isOwedAStart : !model.isStopped)
                && (isPressInSettings || startsWhenTold(event) || event == .resumed
                    || (event == .launched && model.isTold && model.isAutomatic))
        case .stop: event == .stopped || (event == .ended && model.isStopped)
        case .check: !model.isStopped
        case .showWindow: event == .pressedUpdate && !model.isStopped
        case .closeWindow: event == .closedWindow || event == .stopped
        case .download: isYes
        case .installAndReopen: (event == .ready || isYes) && !model.isStopped
        case .openDownloadPage: event == .pressedDownloadPage
        default: true
        }
        return isAllowed ? [] : ["\(step) without its reason"]
    }

    /// What may not be left behind once the steps are taken: nobody may be kept waiting, and nothing may go on while
    /// Sight is about to be removed.
    private var restFaults: [String] {
        var faults: [String] = []
        if updater == .waitsForAnswer || updater == .foundReady {
            guard case .offered = model.session, model.window == .live else { return ["a find with no answer"] }
        }
        if updater == .waitsToInstall {
            faults.append("a ready update with no answer")
        }
        let isAtRest = updater == .idle || updater == .notStarted
        if isAtRest, model.session != .none {
            faults.append("the model waits for an updater at rest")
        }
        if isAtRest, model.window == .live {
            faults.append("a window that waits for good")
        }
        if model.isWaiting, model.session != .ending {
            faults.append("a question that is never asked")
        }
        if isAtRest, isOwedAnAnswer {
            faults.append("an answer that is never said")
        }
        return faults + stopFaults
    }

    private var stopFaults: [String] {
        guard model.isStopped else {
            return isOwedAStart && updater == .notStarted ? ["updates that do not go on"] : []
        }
        var faults: [String] = []
        // One that read an old list has its answer to give yet, and nobody waits for that.
        if [.idle, .checking, .waitsForAnswer, .foundReady, .installing].contains(updater)
            || (updater == .hasRead && !isOld)
        {
            faults.append("an updater that goes on while it should end")
        }
        if model.window != nil || !UpdateFixtures.offered(by: model).isEmpty {
            faults.append("something to press while nothing may begin")
        }
        return faults
    }
}

// MARK: - What the person reads

extension UpdateWorld {
    /// Where the window and the row in Settings do not say the same, now and once the last answer is old. That nothing
    /// newer was found may stand in the window only while the row says so too, or says that it checks again. Neither
    /// may say it while a newer release is known that this Mac can't take. The row then names that one, also after a
    /// check that failed, and nothing offers to install it.
    var contradictions: [String] {
        [0, UpdateModel.answerLasts + 120].compactMap { later in
            let moment = UpdateFixtures.now.addingTimeInterval(later)
            let window = model.windowContent(now: moment, formatter: UpdateFixtures.formatter)
            let row = model.settingsRow(now: moment, formatter: UpdateFixtures.formatter).text
            let (next, running) = (UpdateFixtures.next, UpdateFixtures.running)
            let known = isOutOfReach
                ? UpdateText.outOfReach(next, UpdateFixtures.obstacle, over: running)
                : UpdateText.isAvailable(next, over: running)
            if isOutOfReach {
                let isSaid = window?.headline == UpdateText.noNewerFound || row.contains(UpdateText.upToDate)
                let isOffered = model.newer != nil || window?.actions.contains(.updateAndReopen) == true
                let isHidden = later == 0 && !row.contains(known) && !row.contains(UpdateText.checking)
                if isSaid || isOffered || isHidden {
                    return "a newer release out of reach, and the row says: \(row)"
                }
            }
            if let fault = Self.contradiction(aboutFault: window, row: row, known: known) {
                return fault
            }
            guard window?.headline == UpdateText.noNewerFound,
                  !row.contains(UpdateText.upToDate), !row.contains(UpdateText.checking)
            else { return nil }
            return "after \(Int(later)) s the window says that nothing newer was found, and the row says: \(row)"
        }
    }

    /// While the window tells of a check that failed, it says what is known of a newer version if the row does, and the
    /// row says that the list was not signed, unless it checks again.
    private static func contradiction(
        aboutFault window: UpdateWindowContent?, row: String, known: String
    ) -> String? {
        let faults = [UpdateFault.noAnswer, .listNotSigned].map {
            UpdateText.fault($0, release: nil, running: UpdateFixtures.running)
        }
        guard let window, faults.contains(window.headline) else { return nil }
        if row.contains(known), window.detail?.contains(known) != true {
            return "the window doesn't name the version that the row names: \(row)"
        }
        if window.headline == faults[1], !row.contains(faults[1]), !row.contains(UpdateText.checking) {
            return "the window tells of a list that wasn't signed, and the row says: \(row)"
        }
        return nil
    }
}
