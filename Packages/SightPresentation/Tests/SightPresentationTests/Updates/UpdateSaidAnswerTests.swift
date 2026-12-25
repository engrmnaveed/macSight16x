// SPDX-License-Identifier: Apache-2.0

import SightExplain
@testable import SightPresentation
import Testing

/// When VoiceOver says what became of "Check now" in Settings (docs/engineering/views.md §19.7). Only the row's words
/// change there, and nothing moves the focus to them. `UpdateModelOrderTests` holds the rule over every order there is.
@Suite(.hangCeiling)
struct UpdateSaidAnswerTests {
    private typealias Fixture = UpdateFixtures

    private static let nothingNewer = UpdateModel.Event.nothingNewer(date: Fixture.now)

    private func timesSaid(_ events: [UpdateModel.Event], in start: UpdateModel = Fixture.model()) -> Int {
        Fixture.run([.launched] + events, in: start).steps.count { $0 == .sayAnswer }
    }

    /// Every way a check can end, also one that ends with no answer at all.
    private static let answers: [UpdateModel.Event] = [
        nothingNewer, .outOfReach(Fixture.next, Fixture.obstacle, date: Fixture.now),
        .found(Fixture.offer, date: Fixture.now), .found(Fixture.readyOffer, date: Fixture.now),
        .failed(.noAnswer), .failed(.listNotSigned), .ended,
    ]

    @Test(arguments: answers)
    func `what became of Check now is said once, and not of the daily check after it`(answer: UpdateModel.Event) {
        let asked = Fixture.run([.launched, .pressedCheckNow])
        #expect(!asked.steps.contains(.sayAnswer))
        let answered = Fixture.run([answer], in: asked.model)
        #expect(answered.steps.last == .sayAnswer)
        // It is the row that is said, so the row has the answer by then.
        #expect(answered.model.settingsRow(now: Fixture.now, formatter: Fixture.formatter).text != "Checking…")
        #expect(timesSaid([.ended, .began, answer, .ended], in: answered.model) == 0)
    }

    @Test func `a daily check says nothing by itself`() {
        #expect(timesSaid([.began, Self.nothingNewer, .ended]) == 0)
    }

    /// VoiceOver goes to the headline of the window.
    @Test func `an answer to what the window asked last is not said in Settings`() {
        #expect(timesSaid([.pressedUpdate, Self.nothingNewer]) == 0)
        #expect(timesSaid([.pressedCheckNow, .pressedUpdate, Self.nothingNewer]) == 0)
    }

    /// The person is in Settings, and the window is behind it. A headline there that stays the same is not said, and
    /// nobody knows whether VoiceOver goes to a new one. Once too often is better than not at all.
    @Test(arguments: answers)
    func `what became of Check now is said in Settings also while the window shows it`(answer: UpdateModel.Event) {
        let before: [[UpdateModel.Event]] = [
            // The window has an answer, or asks and gets this one.
            [.pressedUpdate, Self.nothingNewer, .ended, .pressedCheckNow], [.pressedUpdate, .pressedCheckNow],
        ]
        // What the window says of an answer to a question of its own.
        let headline = Self.headline(Fixture.run([.launched, .pressedUpdate, answer]).model)
        for events in before {
            let answered = Fixture.run([.launched] + events + [answer])
            #expect(answered.steps.count { $0 == .sayAnswer } == 1)
            #expect(headline != nil && Self.headline(answered.model) == headline)
        }
    }

    private static func headline(_ model: UpdateModel) -> String? {
        model.windowContent(now: Fixture.now, formatter: Fixture.formatter)?.headline
    }

    @Test func `a press during a daily check gets that answer`() {
        #expect(timesSaid([.began, .pressedCheckNow, Self.nothingNewer]) == 1)
    }

    /// The answer that was there already is not the one that was asked for.
    @Test func `a press that waits its turn gets the answer of its own check`() {
        let waiting: [UpdateModel.Event] = [.began, Self.nothingNewer, .pressedCheckNow, .ended]
        #expect(timesSaid(waiting) == 0)
        #expect(timesSaid(waiting + [Self.nothingNewer]) == 1)
    }

    /// Closing the window takes back what was asked there, and not what was asked in Settings.
    @Test func `a press that waits its turn is not lost when the window closes`() {
        let answered: [UpdateModel.Event] = [.pressedUpdate, Self.nothingNewer]
        #expect(timesSaid(answered + [.pressedCheckNow, .closedWindow, .ended, Self.nothingNewer]) == 1)
        let taken = Fixture.run([.launched] + answered + [.pressedUpdate, .closedWindow, .ended])
        #expect(taken.steps.count { $0 == .check } == 1)
    }

    @Test func `nothing is said of a check that ended because Sight is being removed`() {
        #expect(timesSaid([.pressedCheckNow, .stopped, .resumed, .began, Self.nothingNewer]) == 0)
    }
}
