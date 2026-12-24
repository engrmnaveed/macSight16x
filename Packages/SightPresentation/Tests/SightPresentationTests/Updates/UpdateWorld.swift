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
        /// It found a release and waits for `putOff` or `download`.
        case waitsForAnswer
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

    /// Whether the person agreed to the release that the updater is at, and did not stop it since.
    private(set) var hasAgreed = false

    private var wasLaunched = false

    init(_ model: UpdateModel) {
        self.model = model
    }

    // MARK: - What can happen

    /// Everything that can happen next: what the person can press where it is shown, and what the updater can do.
    var moves: [Move] {
        (wasLaunched ? personsEvents : [.launched]).map { Move(event: $0, updater: updater) } + updatersMoves
    }

    private var personsEvents: [UpdateModel.Event] {
        var events: [UpdateModel.Event] = [.pressedCheckNow, .turned(isAutomatic: true), .turned(isAutomatic: false)]
        if !model.isTold {
            events += [.told(isAutomatic: true), .told(isAutomatic: false)]
        }
        let actions = UpdateFixtures.offered(by: model)
        if !actions.isDisjoint(with: [.update, .tryAgain]) {
            events.append(.pressedUpdate)
        }
        if actions.contains(.updateAndReopen) {
            events += [.agreed(mayReplace: true), .agreed(mayReplace: false)]
        }
        if actions.contains(.openDownloadPage) {
            events.append(.pressedDownloadPage)
        }
        return events + (model.window == nil ? [] : [.closedWindow])
    }

    private var updatersMoves: [Move] {
        switch updater {
        case .notStarted, .waitsForAnswer, .waitsToInstall:
            []
        case .idle:
            model.isAutomatic ? [Move(event: .began, updater: .checking)] : []
        case .checking:
            [
                Move(event: .nothingNewer(date: UpdateFixtures.now), updater: .ending),
                Move(event: .found(UpdateFixtures.offer, date: UpdateFixtures.now), updater: .waitsForAnswer),
                Move(event: .found(Self.notNewer, date: UpdateFixtures.now), updater: .waitsForAnswer),
                Move(event: .failed(.noAnswer), updater: .ending),
                Move(event: .failed(.listNotSigned), updater: .ending),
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

    private static let notNewer = UpdateOffer(release: UpdateFixtures.running, notes: UpdateFixtures.notes)

    // MARK: - Making it happen

    /// Makes one move, and returns the steps the model gave with every rule that was broken.
    mutating func make(_ move: Move) -> (steps: [UpdateModel.Step], faults: [String]) {
        updater = move.updater
        guard let event = move.event else { return ([], []) }
        let before = model
        wasLaunched = wasLaunched || event == .launched
        if event == .agreed(mayReplace: true) {
            hasAgreed = true
        }
        if [.began, .ended].contains(event) {
            hasAgreed = false
        }
        let steps = model.handle(event)
        var faults = steps.flatMap { step in
            [take(step)].compactMap(\.self) + Self.rulesBroken(by: step, at: event, before: before)
        }
        faults += restFaults
        return (steps, faults.map { "\($0): \(event) in \(before), steps \(steps)" })
    }

    /// The updater takes a step. Returns what is wrong when it cannot.
    private mutating func take(_ step: UpdateModel.Step) -> String? {
        switch (step, updater) {
        case (.start, .notStarted): updater = .idle
        case (.check, .idle): (updater, hasAgreed) = (.checking, false)
        case (.putOff, .waitsForAnswer), (.abandon, .waitsToInstall): updater = .ending
        case (.download, .waitsForAnswer) where hasAgreed: updater = .downloading
        case (.cancel, .downloading): (updater, hasAgreed) = (.ending, false)
        // Too late: the updater goes on to `ready`, and has to be told there.
        case (.cancel, .unpacking): hasAgreed = false
        case (.installAndReopen, .waitsToInstall) where hasAgreed: updater = .installing
        case (.setAutomatic, _), (.keep, _), (.showWindow, _), (.closeWindow, _), (.openDownloadPage, _): break
        default: return "the updater cannot take \(step) while it is at \(updater)"
        }
        return nil
    }

    /// The rules about the person: what each step needs them to have done.
    private static func rulesBroken(
        by step: UpdateModel.Step, at event: UpdateModel.Event, before: UpdateModel
    ) -> [String] {
        let isPressInSettings = [.pressedCheckNow, .turned(isAutomatic: true), .pressedUpdate].contains(event)
        let isAllowed = switch step {
        case .start:
            before.setup.mayAsk && (isPressInSettings || event == .told(isAutomatic: true)
                || (event == .launched && before.isTold && before.isAutomatic))
        case .showWindow: event == .pressedUpdate
        case .closeWindow: event == .closedWindow
        case .download: event == .agreed(mayReplace: true)
        case .openDownloadPage: event == .pressedDownloadPage
        default: true
        }
        return isAllowed ? [] : ["\(step) without its reason"]
    }

    /// What may not be left behind once the steps are taken: nobody may be kept waiting.
    private var restFaults: [String] {
        var faults: [String] = []
        if updater == .waitsForAnswer {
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
        return faults
    }

    /// Where the window and the row in Settings do not say the same, now and once the last answer is old. That nothing
    /// newer was found may stand in the window only while the row says so too, or says that it checks again.
    var contradictions: [String] {
        [0, UpdateModel.answerLasts + 120].compactMap { later in
            let moment = UpdateFixtures.now.addingTimeInterval(later)
            let window = model.windowContent(now: moment, formatter: UpdateFixtures.formatter)
            let row = model.settingsRow(now: moment, formatter: UpdateFixtures.formatter).text
            guard window?.headline == UpdateText.noNewerFound,
                  !row.contains(UpdateText.upToDate), !row.contains(UpdateText.checking)
            else { return nil }
            return "after \(Int(later)) s the window says that nothing newer was found, and the row says: \(row)"
        }
    }
}
