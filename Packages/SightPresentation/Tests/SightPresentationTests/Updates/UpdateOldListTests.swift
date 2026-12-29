// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
@testable import SightPresentation
import Testing

/// A list of versions that is older than one before it (docs/engineering/updates.md §4.4). It is signed, so the updater
/// takes it for ours. It is no answer, nothing in it is offered, and what an earlier list named stays known.
/// `UpdateModelOrderTests` holds that over every order of things.
@Suite(.hangCeiling)
struct UpdateOldListTests {
    private typealias Fixture = UpdateFixtures

    private static let older = Fixture.release("0.9.9", 2)
    private static let newest = Fixture.release("1.0.3", 6)

    /// A model that learned of a release from yesterday's list, whichever release runs.
    private static func model(knowing listed: UpdateRelease, running: UpdateRelease = Fixture.running) -> UpdateModel {
        let newest = listed.isNewer(than: running) ? listed : running
        return Fixture.model(
            Fixture.setup(running: running),
            answer: UpdateAnswer(date: Fixture.yesterday, newest: newest, listed: listed)
        )
    }

    private func row(_ model: UpdateModel) -> String {
        model.settingsRow(now: Fixture.now, formatter: Fixture.formatter).text
    }

    /// What an old list names, and what the updater says came of the check.
    struct Old: Sendable {
        let named: UpdateRelease?
        let answer: UpdateModel.Event
        var left: [UpdateModel.Step] = []
    }

    @Test(arguments: [
        Old(named: nil, answer: .nothingNewer(date: Fixture.now)),
        Old(named: Fixture.running, answer: .nothingNewer(date: Fixture.now)),
        Old(named: Fixture.next, answer: .outOfReach(Fixture.next, Fixture.obstacle, date: Fixture.now)),
        Old(named: Fixture.next, answer: .found(Fixture.offer, date: Fixture.now), left: [.putOff]),
        Old(named: Fixture.next, answer: .failed(.noAnswer)),
    ], [UpdateModel.Event.began, .pressedCheckNow, .pressedUpdate])
    func `an old list takes back nothing that is known, and nothing in it is offered`(
        old: Old, beginning: UpdateModel.Event
    ) {
        let start = Fixture.run([.launched, beginning], in: Self.model(knowing: Fixture.later)).model
        let run = Fixture.run([.read(old.named), old.answer, .ended], in: start)
        #expect(run.model.answer == start.answer)
        #expect(run.model.newer == Fixture.later)
        #expect(run.model.fault == .noAnswer)
        #expect(run.model.session == .none)
        // Nothing is kept, and a release that was found is only left.
        #expect(run.steps.filter { $0 != .sayAnswer } == old.left)
        #expect(row(run.model) == "Version 1.0.2 is available.")
        let window = run.model.windowContent(now: Fixture.now, formatter: Fixture.formatter)
        #expect(window?.headline == (beginning == .pressedUpdate ? "Couldn't check." : nil))
        #expect(window?.detail
            == (beginning == .pressedUpdate ? "Version 1.0.2 is available. Last checked yesterday at 09:02." : nil))
    }

    /// The person has the newest release already. That the list is an old one is still worth a word.
    @Test func `with nothing newer known, an old list is a check that failed`() {
        let run = Fixture.run(
            [.launched, .began, .read(Fixture.running), .nothingNewer(date: Fixture.now), .ended],
            in: Self.model(knowing: Fixture.next, running: Fixture.next)
        )
        #expect(row(run.model) == "Couldn't check. Last checked yesterday at 09:02.")
    }

    @Test(arguments: [Fixture.later, Self.newest])
    func `a list that is as new as the last one, or newer, is believed`(named: UpdateRelease) {
        let offer = UpdateOffer(release: named, notes: Fixture.notes)
        let run = Fixture.run(
            [.launched, .began, .read(named), .found(offer, date: Fixture.now), .ended],
            in: Self.model(knowing: Fixture.later)
        )
        #expect(run.model.answer == UpdateAnswer(date: Fixture.now, newest: named, listed: named))
        #expect(run.model.fault == nil)
    }

    /// A candidate is newer than every release in the list. What ran then is no release that a list has named.
    @Test func `a copy that is newer than the list is up to date, today and tomorrow`() {
        var model = Fixture.model(Fixture.setup(running: Fixture.later))
        for _ in 1 ... 2 {
            model = Fixture.run(
                [.launched, .began, .read(Fixture.next), .nothingNewer(date: Fixture.now), .ended], in: model
            ).model
            #expect(row(model) == "Up to date. Last checked today at 10:02.")
            #expect(model.answer?.listed == Fixture.next)
        }
    }

    /// The updater finds one that is ready since an earlier run without reading a list.
    @Test func `what a list named is kept with an answer that came without one`() {
        let run = Fixture.run(
            [.launched, .began, .found(Fixture.readyOffer, date: Fixture.now), .ended],
            in: Self.model(knowing: Fixture.later)
        )
        #expect(run.model.answer == UpdateAnswer(date: Fixture.now, newest: Fixture.next, listed: Fixture.later))
    }

    // MARK: - A list that is not signed

    /// After 20 days the updater reads one (docs/engineering/updates.md §3.2). Anybody can have written it.
    @Test func `a list that is not signed may not be old either, and has no signed one refused after it`() {
        let known = Self.model(knowing: Fixture.later)
        let old = Fixture.run(
            [.launched, .began, .read(Fixture.next, isSigned: false), .found(Fixture.offer, date: Fixture.now), .ended],
            in: known
        )
        #expect(old.model.answer == known.answer)
        #expect(old.model.fault == .noAnswer)

        let made = UpdateOffer(release: Self.newest, notes: Fixture.notes)
        let new = Fixture.run(
            [.launched, .began, .read(Self.newest, isSigned: false), .found(made, date: Fixture.now), .ended], in: known
        )
        #expect(new.model.answer == UpdateAnswer(date: Fixture.now, newest: Self.newest, listed: Fixture.later))

        let later = UpdateOffer(release: Fixture.later, notes: Fixture.notes)
        let signed = Fixture.run(
            [.began, .read(Fixture.later), .found(later, date: Fixture.now), .ended], in: new.model
        )
        #expect(signed.model.answer == UpdateAnswer(date: Fixture.now, newest: Fixture.later, listed: Fixture.later))
    }

    // MARK: - Between two runs

    @Test @MainActor func `the next run knows what a list named, and a record without it is one all the same`() {
        let storage = ScriptedStorage()
        let store = UpdateAnswerStore(storage: storage)
        let answer = UpdateAnswer(date: Fixture.now, newest: Fixture.running, listed: Self.older)
        store.keep(answer)
        #expect(store.read() == answer)
        let bare = UpdateAnswer(date: Fixture.now, newest: Fixture.next)
        store.keep(bare)
        #expect(store.read() == bare)
    }
}
