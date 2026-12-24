// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
@testable import SightPresentation
import Testing

/// The model joined with an updater and the app: what is made, in which order things are carried out, and what an
/// uninstall gets. The updater here is made up, and so are the window and the page.
@MainActor
struct AppUpdatesTests {
    private typealias Fixture = UpdateFixtures

    /// One copy of Sight with everything about it made up.
    private struct Copy {
        let updates: AppUpdates
        let mac: ScriptedUpdater
        let answers: UpdateAnswerStore
        let isMade: Bool
    }

    /// Makes a copy that keeps its answers in memory, for as long as `body` runs.
    private func withCopy(
        _ setup: UpdateSetup = Fixture.setup(), isTold: Bool = true, isAutomatic: Bool = true, hasUpdater: Bool = true,
        kept: UpdateAnswer? = nil, _ body: (Copy) async throws -> Void
    ) async throws {
        let answers = UpdateAnswerStore(storage: ScriptedStorage())
        if let kept {
            answers.keep(kept)
        }
        let mac = ScriptedUpdater(isAutomatic: isAutomatic)
        var isMade = false
        let updates = AppUpdates(
            setup: setup, isTold: isTold, answers: answers,
            acts: .init(
                showWindow: { mac.calls.append(.showWindow) },
                closeWindow: { mac.closeWindow() },
                openDownloadPage: { mac.calls.append(.openDownloadPage) }
            )
        ) {
            isMade = true
            return hasUpdater ? mac : nil
        }
        mac.updates = updates
        try await body(Copy(updates: updates, mac: mac, answers: answers, isMade: isMade))
    }

    // MARK: - What is made

    @Test(arguments: [
        Fixture.setup(.demo), Fixture.setup(.tests), Fixture.setup(hasAddress: false),
        Fixture.setup(isInApplications: false),
    ])
    func `a copy that may not ask has no updater at all`(setup: UpdateSetup) async throws {
        try await withCopy(setup, kept: UpdateAnswer(date: Fixture.now, newest: Fixture.next)) { copy in
            for event in [UpdateModel.Event.launched, .told(isAutomatic: true), .pressedCheckNow, .pressedUpdate] {
                copy.updates.handle(event)
            }
            copy.updates.agree(at: Fixture.now)
            #expect(!copy.isMade)
            #expect(copy.mac.calls.isEmpty)
            #expect(await copy.updates.stopUpdates(within: .zero))
            #expect(copy.updates.model.answer == nil)
        }
    }

    /// The setup says that there is an address, and the updater cannot be made: nobody may be left waiting for it.
    @Test func `a copy whose updater cannot be made says that it doesn't check`() async throws {
        try await withCopy(hasUpdater: false) { copy in
            #expect(copy.isMade)
            #expect(copy.updates.model.setup.limit == .builtFromSource)
            copy.updates.handle(.pressedCheckNow)
            #expect(copy.updates.model.session == .none)
        }
    }

    /// The updater keeps the setting, and it is read once, at the start.
    @Test func `the switch stands as the updater kept it`() async throws {
        try await withCopy(isAutomatic: false) { copy in
            #expect(!copy.updates.model.isAutomatic)
            copy.updates.handle(.launched)
            #expect(copy.mac.calls.isEmpty)
        }
    }

    // MARK: - When the updater starts

    /// Everything that happens before the person has left the first run or pressed something in Settings.
    @Test func `making it and opening the app start nothing before the first run was left`() async throws {
        try await withCopy(isTold: false) { copy in
            copy.updates.handle(.launched)
            copy.updates.resumeUpdates()
            copy.updates.handle(.closedWindow)
            #expect(copy.mac.calls.isEmpty)
            copy.updates.handle(.told(isAutomatic: true))
            #expect(copy.mac.calls == [.start])
        }
    }

    // MARK: - The order of things

    @Test func `steps are carried out in the order the model gives them`() async throws {
        try await withCopy { copy in
            copy.updates.handle(.launched)
            copy.updates.handle(.pressedUpdate)
            #expect(copy.mac.calls == [.start, .showWindow, .check])
        }
    }

    /// An updater that answers from inside the call. The steps that follow the call come first, then the answer.
    @Test func `what the updater says from inside a call waits its turn`() async throws {
        try await withCopy(isTold: false) { copy in
            copy.mac.answersAtOnce = [.failed(.noAnswer), .ended]
            copy.updates.handle(.pressedUpdate)
            #expect(copy.mac.calls == [.start, .showWindow, .check])
            #expect(copy.updates.model.window == .fault(.noAnswer, nil))
            #expect(copy.updates.model.session == .none)
        }
    }

    /// The app's window says that it was closed whoever closed it.
    @Test func `a window that says it was closed when Sight closes it changes nothing`() async throws {
        try await withCopy { copy in
            copy.updates.handle(.launched)
            copy.updates.handle(.pressedUpdate)
            copy.mac.report(.found(Fixture.offer, date: Fixture.now))
            copy.updates.handle(.closedWindow)
            #expect(copy.mac.calls == [.start, .showWindow, .check, .closeWindow, .putOff])
        }
    }

    // MARK: - The account

    @Test(arguments: [true, false])
    func `the account is looked at when the person agrees`(mayReplace: Bool) async throws {
        try await withCopy { copy in
            copy.updates.handle(.launched)
            copy.updates.handle(.pressedUpdate)
            copy.mac.report(.found(Fixture.offer, date: Fixture.now))
            #expect(copy.mac.looks == 0)
            copy.mac.mayReplace = mayReplace
            // Sooner than the offer can have been read, nothing is looked at and nothing begins.
            copy.updates.handle(.sawOffer)
            copy.updates.agree(at: Fixture.now)
            #expect(copy.mac.looks == 0)
            #expect(copy.updates.model.session == .offered(Fixture.offer))
            copy.updates.agree(at: Fixture.now.addingTimeInterval(UpdateModel.armsAfter))
            #expect(copy.mac.looks == 1)
            #expect(copy.mac.calls.last == (mayReplace ? .download : .putOff))
        }
    }

    // MARK: - What is remembered

    @Test func `an answer is kept for the next run, and one of another shape reads as none`() async throws {
        let found = UpdateAnswer(date: Fixture.now, newest: Fixture.next)
        try await withCopy(kept: found) { copy in
            #expect(copy.updates.model.answer == found)
            copy.updates.handle(.launched)
            copy.mac.report(.began)
            copy.mac.report(.nothingNewer(date: Fixture.now))
            #expect(copy.answers.read() == UpdateAnswer(date: Fixture.now, newest: Fixture.running))
            [.ended, .began, .outOfReach(Fixture.next, Fixture.obstacle, date: Fixture.now)].forEach(copy.mac.report)
            #expect(copy.answers.read() == Fixture.outOfReach())
        }
        let wrong: [SettingValue] = [
            .number(1), .texts(["1.0.1", "4"]), .text(""), .text("{}"),
            .text(#"{"date":1,"newest":{"version":"9","build":1}}"#),
            .text(#"{"date":1,"newest":{"version":"9.0.0","build":-1}}"#),
        ]
        for value in wrong {
            #expect(UpdateAnswerStore(storage: ScriptedStorage([UpdateAnswerStore.key: value])).read() == nil)
        }
    }

    // MARK: - For an uninstall

    @Test func `with nothing under way updates stop at once and go on afterwards`() async throws {
        try await withCopy { copy in
            copy.updates.handle(.launched)
            #expect(await copy.updates.stopUpdates(within: .zero))
            #expect(copy.mac.calls == [.start, .stop])
            copy.updates.resumeUpdates()
            #expect(copy.mac.calls == [.start, .stop, .start])
        }
    }

    /// The word that the download has stopped comes later, and the limit is far away: only the word ends the wait.
    @Test func `a download is cancelled and its end is waited for`() async throws {
        try await withCopy { copy in
            Self.beginDownload(copy)
            copy.mac.answersToCancel = [.ended]
            #expect(await copy.updates.stopUpdates(within: .seconds(3600)))
            #expect(copy.mac.calls.suffix(3) == [.closeWindow, .cancel, .stop])
        }
    }

    @Test func `an update that gets ready while it is waited for is given up`() async throws {
        try await withCopy { copy in
            Self.beginDownload(copy)
            copy.mac.report(.progressed(.unpacking))
            copy.mac.answersToAbandon = [.ended]
            let stopping = Task { await copy.updates.stopUpdates(within: .seconds(3600)) }
            while !copy.updates.model.isStopped {
                await Task.yield()
            }
            copy.mac.report(.ready)
            #expect(await stopping.value)
            #expect(copy.mac.calls.suffix(3) == [.closeWindow, .abandon, .stop])
        }
    }

    /// The limit has passed and it is still unpacking. Sight stays, and the update the person agreed to goes on.
    @Test func `an update that unpacks for too long keeps Sight, and is installed`() async throws {
        try await withCopy { copy in
            Self.beginDownload(copy)
            copy.mac.report(.progressed(.unpacking))
            #expect(await !copy.updates.stopUpdates(within: .zero))
            copy.updates.resumeUpdates()
            copy.mac.report(.ready)
            #expect(copy.mac.calls.last == .installAndReopen)
            #expect(copy.updates.uninstallStage == .beingInstalled)
            #expect(await !copy.updates.stopUpdates(within: .seconds(3600)))
        }
    }

    @Test func `the wait ends when its task is cancelled`() async throws {
        try await withCopy { copy in
            Self.beginDownload(copy)
            copy.mac.report(.progressed(.unpacking))
            let stopping = Task { await copy.updates.stopUpdates(within: .seconds(3600)) }
            while !copy.updates.model.isStopped {
                await Task.yield()
            }
            stopping.cancel()
            #expect(await !stopping.value)
        }
    }

    private static func beginDownload(_ copy: Copy) {
        copy.updates.handle(.launched)
        copy.updates.handle(.pressedUpdate)
        copy.mac.report(.found(Fixture.offer, date: Fixture.now))
        copy.mac.mayReplace = true
        copy.updates.handle(.readOffer)
        copy.updates.agree(at: Fixture.now)
    }
}

/// An updater, a window and a page that are made up: it notes each call, and answers as a test says.
@MainActor
final class ScriptedUpdater: UpdaterService {
    /// What was called, in order.
    enum Call: Equatable {
        case start, stop, check, putOff, download, cancel, installAndReopen, abandon
        case setAutomatic(Bool)
        case showWindow, closeWindow, openDownloadPage
    }

    var report: @MainActor (UpdateModel.Report) -> Void = { _ in }
    var calls: [Call] = []
    private(set) var isAutomatic: Bool

    /// What it says from inside a check.
    var answersAtOnce: [UpdateModel.Report] = []
    /// What it says a moment after a download was stopped, and after an update was given up.
    var answersToCancel: [UpdateModel.Report] = []
    var answersToAbandon: [UpdateModel.Report] = []

    var mayReplace = false
    private(set) var looks = 0

    /// Told when the window closes, as the app's window tells it.
    weak var updates: AppUpdates?

    init(isAutomatic: Bool) {
        self.isAutomatic = isAutomatic
    }

    func mayReplaceApp() -> Bool {
        looks += 1
        return mayReplace
    }

    func start() {
        calls.append(.start)
    }

    func stop() {
        calls.append(.stop)
    }

    func setAutomatic(_ isAutomatic: Bool) {
        calls.append(.setAutomatic(isAutomatic))
        self.isAutomatic = isAutomatic
    }

    func check() {
        calls.append(.check)
        answersAtOnce.forEach(report)
    }

    func putOff() {
        calls.append(.putOff)
    }

    func download() {
        calls.append(.download)
    }

    func cancel() {
        calls.append(.cancel)
        sayLater(answersToCancel)
    }

    func installAndReopen() {
        calls.append(.installAndReopen)
    }

    func abandon() {
        calls.append(.abandon)
        sayLater(answersToAbandon)
    }

    func closeWindow() {
        calls.append(.closeWindow)
        updates?.handle(.closedWindow)
    }

    private func sayLater(_ reports: [UpdateModel.Report]) {
        guard !reports.isEmpty else { return }
        Task {
            reports.forEach(report)
        }
    }
}
