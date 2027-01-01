// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
@testable import SightPresentation
import Testing

/// The model joined with an updater and the app: what is made, in which order things are carried out, and what each
/// press does. The updater here is made up, and so are the window and the page (`UpdateCopy`).
@Suite(.hangCeiling)
@MainActor
struct AppUpdatesTests {
    private typealias Fixture = UpdateFixtures

    // MARK: - What is made

    @Test(arguments: [
        Fixture.setup(.demo), Fixture.setup(.tests), Fixture.setup(hasAddress: false),
        Fixture.setup(isInApplications: false),
    ])
    func `a copy that may not ask has no updater at all`(setup: UpdateSetup) async throws {
        try await UpdateCopy.with(setup, kept: UpdateAnswer(date: Fixture.now, newest: Fixture.next)) { copy in
            for event in [UpdateModel.Event.launched, .told] {
                copy.updates.handle(event)
            }
            UpdateAction.allCases.forEach(copy.updates.press)
            copy.updates.pressSettingsRow()
            #expect(!copy.isMade)
            #expect(copy.mac.calls.isEmpty)
            #expect(await copy.updates.stopUpdates(within: .zero))
            #expect(copy.updates.model.answer == nil)
        }
    }

    /// The setup says that there is an address, and the updater cannot be made: nobody may be left waiting for it.
    @Test func `a copy whose updater cannot be made says that it doesn't check`() async throws {
        try await UpdateCopy.with(hasUpdater: false) { copy in
            #expect(copy.isMade)
            #expect(copy.updates.model.setup.limit == .builtFromSource)
            copy.updates.handle(.pressedCheckNow)
            #expect(copy.updates.model.session == .none)
        }
    }

    /// The updater keeps the setting, and it is read once, at the start.
    @Test func `the switch stands as the updater kept it`() async throws {
        try await UpdateCopy.with(isAutomatic: false) { copy in
            #expect(!copy.updates.model.isAutomatic)
            copy.updates.handle(.launched)
            #expect(copy.mac.calls.isEmpty)
        }
    }

    /// Demo mode shows a sample answer in the place of one, and a live copy never does.
    @Test func `demo mode alone shows the sample answer`() async throws {
        let sample = UpdateAnswer(date: Fixture.now, newest: Fixture.running)
        let kept = UpdateAnswer(date: Fixture.now, newest: Fixture.next)
        try await UpdateCopy.with(Fixture.setup(.demo), kept: kept, sample: sample) { copy in
            #expect(copy.updates.model.answer == sample)
        }
        for setup in [Fixture.setup(), Fixture.setup(.tests), Fixture.setup(hasAddress: false)] {
            try await UpdateCopy.with(setup, sample: sample) { #expect($0.updates.model.answer == nil) }
        }
    }

    // MARK: - What a press does

    /// Each button of the window, and the row's in Settings, by the words on it.
    @Test func `each button does what it says`() async throws {
        let presses: [(UpdateAction, [ScriptedUpdater.Call])] = [
            (.checkNow, [.check]), (.update, [.showWindow]), (.updateAndReopen, [.download]),
            (.notNow, [.closeWindow, .putOff]), (.cancel, [.closeWindow, .putOff]), (.tryAgain, [.showWindow]),
            (.openDownloadPage, [.openDownloadPage]), (.close, [.closeWindow, .putOff]),
        ]
        #expect(presses.map(\.0) == UpdateAction.allCases)
        for (action, calls) in presses {
            try await UpdateCopy.with { copy in
                copy.mac.mayReplace = true
                copy.updates.handle(.launched)
                if action != .checkNow {
                    copy.updates.press(.update)
                    copy.mac.report(.found(Fixture.offer, date: Fixture.now))
                    copy.updates.handle(.readOffer)
                }
                copy.mac.calls = []
                copy.updates.press(action)
                #expect(copy.mac.calls == calls, "\(action)")
            }
        }
    }

    /// One button in Settings, whose words change with what is known.
    @Test func `the row's button does what it says at the moment of the press`() async throws {
        let known = UpdateAnswer(date: Fixture.yesterday, newest: Fixture.next)
        for (kept, calls) in [(nil, [.start, .check]), (known, [.start, .showWindow, .check])]
            as [(UpdateAnswer?, [ScriptedUpdater.Call])]
        {
            try await UpdateCopy.with(kept: kept) { copy in
                copy.updates.pressSettingsRow()
                #expect(copy.mac.calls == calls)
            }
        }
        try await UpdateCopy.with(Fixture.setup(hasAddress: false)) { copy in
            copy.updates.pressSettingsRow()
            #expect(copy.mac.calls.isEmpty)
        }
    }

    @Test func `the answer to Check now is said once the row has it`() async throws {
        try await UpdateCopy.with { copy in
            copy.updates.press(.checkNow)
            copy.mac.report(.nothingNewer(date: Fixture.now))
            #expect(copy.mac.calls == [.start, .check, .sayAnswer])
            #expect(copy.updates.model.answer?.date == Fixture.now)
        }
    }

    // MARK: - When the updater starts

    /// Everything that happens before the person has left the first run or pressed something in Settings.
    @Test func `making it and opening the app start nothing before the first run was left`() async throws {
        try await UpdateCopy.with(isTold: false) { copy in
            copy.updates.handle(.launched)
            copy.updates.resumeUpdates()
            copy.updates.handle(.closedWindow)
            #expect(copy.mac.calls.isEmpty)
            copy.updates.handle(.told)
            #expect(copy.mac.calls == [.start])
        }
    }

    // MARK: - The order of things

    /// A press while the library is finishing the last check must not get two fresh minutes when it can ask.
    @Test func `a check waits from its first press even across the end of the last one`() async throws {
        try await UpdateCopy.with { copy in
            copy.updates.press(.checkNow)
            copy.mac.report(.failed(.noAnswer))
            copy.mac.checkTime += .seconds(10)
            let press = copy.mac.checkTime
            copy.updates.press(.update)
            copy.mac.checkTime += .seconds(60)
            copy.updates.press(.checkNow)
            copy.mac.checkTime += .seconds(30)
            copy.mac.report(.ended)
            #expect(copy.mac.askedAt == press)
            #expect(copy.mac.calls.filter { $0 == .check }.count == 2)
        }
    }

    @Test func `steps are carried out in the order the model gives them`() async throws {
        try await UpdateCopy.with { copy in
            copy.updates.handle(.launched)
            copy.updates.handle(.pressedUpdate)
            #expect(copy.mac.calls == [.start, .showWindow, .check])
        }
    }

    /// An updater that answers from inside the call. The steps that follow the call come first, then the answer.
    @Test func `what the updater says from inside a call waits its turn`() async throws {
        try await UpdateCopy.with(isTold: false) { copy in
            copy.mac.answersAtOnce = [.failed(.noAnswer), .ended]
            copy.updates.handle(.pressedUpdate)
            #expect(copy.mac.calls == [.start, .showWindow, .check])
            #expect(copy.updates.model.window == .fault(.noAnswer, nil))
            #expect(copy.updates.model.session == .none)
        }
    }

    /// The app's window says that it was closed whoever closed it.
    @Test func `a window that says it was closed when Sight closes it changes nothing`() async throws {
        try await UpdateCopy.with { copy in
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
        try await UpdateCopy.with { copy in
            copy.updates.handle(.launched)
            copy.updates.handle(.pressedUpdate)
            copy.mac.report(.found(Fixture.offer, date: Fixture.now))
            #expect(copy.mac.looks == 0)
            copy.mac.mayReplace = mayReplace
            // Sooner than the offer can have been read, nothing is looked at and nothing begins.
            copy.updates.showedOffer()
            copy.updates.press(.updateAndReopen)
            #expect(copy.mac.looks == 0)
            #expect(copy.updates.model.session == .offered(Fixture.offer))
            copy.mac.now += UpdateModel.armsAfter
            copy.updates.press(.updateAndReopen)
            #expect(copy.mac.looks == 1)
            #expect(copy.mac.calls.last == (mayReplace ? .download : .putOff))
        }
    }

    /// The window was behind others, or its app was, so the time before it came to the front says nothing.
    @Test func `an offer that comes to the front again is to be read first`() async throws {
        try await UpdateCopy.with { copy in
            copy.mac.mayReplace = true
            copy.updates.press(.update)
            copy.mac.report(.found(Fixture.offer, date: Fixture.now))
            copy.updates.showedOffer()
            copy.mac.now += 3600
            copy.updates.showedOffer()
            copy.updates.press(.updateAndReopen)
            #expect(copy.updates.model.session == .offered(Fixture.offer))
            copy.mac.now += UpdateModel.armsAfter
            copy.updates.press(.updateAndReopen)
            #expect(copy.mac.calls.last == .download)
        }
    }

    // MARK: - What is remembered

    @Test func `an answer is kept for the next run, and one of another shape reads as none`() async throws {
        let found = UpdateAnswer(date: Fixture.now, newest: Fixture.next)
        try await UpdateCopy.with(kept: found) { copy in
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
}
