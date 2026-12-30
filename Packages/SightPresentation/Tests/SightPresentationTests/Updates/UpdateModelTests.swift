// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
@testable import SightPresentation
import Testing

/// The model of updates in the runs a person meets. `UpdateModelOrderTests` goes through every order there is.
@Suite(.hangCeiling)
struct UpdateModelTests {
    private typealias Fixture = UpdateFixtures
    private static let answered = UpdateAnswer(date: Fixture.now, newest: Fixture.running)
    private static let found = UpdateAnswer(date: Fixture.now, newest: Fixture.next)

    // MARK: - When the updater starts

    @Test func `a launch starts the updater once the person has been told, and only once`() {
        #expect(Fixture.run([.launched, .launched]).steps == [.start])
    }

    @Test func `a launch starts nothing before the first run was left`() {
        let start = Fixture.model(isTold: false)
        let early = Fixture.run([.launched], in: start)
        #expect(early.steps.isEmpty)
        #expect(Fixture.run([.told], in: early.model).steps == [.start])
    }

    /// The switch on the last screen of the first run. It is stored as it is turned, either way, and "Done" goes by it.
    @Test func `the switch in the first run is stored at once, and starts nothing by itself`() {
        let start = Fixture.model(isTold: false)
        let turnedOff = Fixture.run([.chosen(isAutomatic: false)], in: start)
        #expect(turnedOff.steps == [.setAutomatic(false)])
        #expect(!turnedOff.model.isAutomatic && !turnedOff.model.isTold)
        #expect(Fixture.run([.told], in: turnedOff.model).steps.isEmpty)
        let turnedOn = Fixture.run([.chosen(isAutomatic: true)], in: turnedOff.model)
        #expect(turnedOn.steps == [.setAutomatic(true)])
        #expect(Fixture.run([.told], in: turnedOn.model).steps == [.start])
    }

    @Test func `with the switch off a launch starts nothing, and a press does`() {
        let off = Fixture.model(isAutomatic: false)
        let launched = Fixture.run([.launched], in: off)
        #expect(launched.steps.isEmpty)
        #expect(Fixture.run([.pressedCheckNow], in: launched.model).steps == [.start, .check])
    }

    /// Settings has the sentence about a check beside the switch and the button, so a press there counts as told.
    @Test func `in Settings the switch and the button start the updater before the first run was left`() {
        let start = Fixture.model(isTold: false, isAutomatic: false)
        #expect(Fixture.run([.turned(isAutomatic: true)], in: start).steps == [.setAutomatic(true), .start])
        #expect(Fixture.run([.pressedCheckNow], in: start).steps == [.start, .check])
    }

    @Test func `the switch turned off stays off and starts nothing`() {
        let turned = Fixture.run([.turned(isAutomatic: false)], in: Fixture.model(isTold: false))
        #expect(turned.steps == [.setAutomatic(false)])
        #expect(Fixture.run([.turned(isAutomatic: false)], in: turned.model).steps.isEmpty)
    }

    // MARK: - The daily check

    @Test func `a daily check that finds nothing newer is remembered, and nothing opens`() {
        let day = Fixture.run([.launched, .began, .nothingNewer(date: Fixture.now), .ended])
        #expect(day.steps == [.start, .keep(Self.answered)])
        #expect(day.model.answer == Self.answered)
        #expect(day.model.window == nil)
    }

    @Test func `a daily check that finds a newer version remembers it, puts it off, and opens nothing`() {
        let day = Fixture.run([.launched, .began, .found(Fixture.offer, date: Fixture.now), .ended])
        #expect(day.steps == [.start, .keep(Self.found), .putOff])
        #expect(day.model.newer == Fixture.next)
        #expect(day.model.window == nil)
    }

    @Test func `a daily check with no answer is said and keeps the last answer`() {
        let old = UpdateAnswer(date: Fixture.yesterday, newest: Fixture.running)
        let day = Fixture.run([.launched, .began, .failed(.noAnswer), .ended], in: Fixture.model(answer: old))
        #expect(day.steps == [.start])
        #expect(day.model.answer == old)
        #expect(day.model.fault == .noAnswer)
        #expect(Fixture.run([.began, .nothingNewer(date: Fixture.now)], in: day.model).model.fault == nil)
    }

    // MARK: - Update…

    @Test func `pressing Update asks afresh and shows the newest version, not the one that was remembered`() {
        let known = Fixture.model(answer: Self.found)
        let newest = UpdateOffer(release: Fixture.later, notes: Fixture.notes)
        let pressed = Fixture.run([.launched, .pressedUpdate, .found(newest, date: Fixture.now)], in: known)
        let answer = UpdateAnswer(date: Fixture.now, newest: Fixture.later)
        #expect(pressed.steps == [.start, .showWindow, .check, .keep(answer)])
        #expect(pressed.model.session == .offered(newest))
    }

    @Test func `the whole way to the new version`() {
        let whole = Fixture.run([
            .launched, .pressedUpdate, .found(Fixture.offer, date: Fixture.now), .readOffer, .agreed(mayReplace: true),
            .progressed(.downloading(received: 1, expected: 2)), .progressed(.unpacking), .ready,
        ])
        #expect(whole.steps == [.start, .showWindow, .check, .keep(Self.found), .download, .installAndReopen])
        #expect(whole.model.session == .working(Fixture.next, .installing))
    }

    @Test func `pressing Not now closes the window and the line stays`() {
        let left = Fixture.run([
            .launched, .pressedUpdate, .found(Fixture.offer, date: Fixture.now), .closedWindow, .ended,
        ])
        #expect(left.steps.suffix(2) == [.closeWindow, .putOff])
        #expect(left.model.newer == Fixture.next)
        #expect(left.model.window == nil)
    }

    /// Finding it again the next day opens nothing either: the line is all there is.
    @Test func `after Not now nothing asks again`() {
        let left = Fixture.run([
            .launched, .pressedUpdate, .found(Fixture.offer, date: Fixture.now), .closedWindow, .ended,
        ])
        let next = Fixture.run([.began, .found(Fixture.offer, date: Fixture.now), .ended], in: left.model)
        #expect(next.steps == [.keep(Self.found), .putOff])
    }

    @Test func `pressing Update when nothing newer is out any more says so in the window`() {
        let gone = Fixture.run(
            [.launched, .pressedUpdate, .nothingNewer(date: Fixture.now), .ended], in: Fixture.model(answer: Self.found)
        )
        #expect(gone.model.window == .answered)
        #expect(gone.model.newer == nil)
    }

    @Test func `pressing Check now answers in its row and opens nothing`() {
        let pressed = Fixture.run([.launched, .pressedCheckNow, .found(Fixture.offer, date: Fixture.now)])
        #expect(pressed.steps == [.start, .check, .keep(Self.found), .putOff, .sayAnswer])
        #expect(pressed.model.window == nil)
    }

    /// A window left open says what is known: it may not go on saying "up to date" after the next daily check.
    @Test func `a window left open follows the daily check and asks for nothing`() {
        let open = Fixture.run([.launched, .pressedUpdate, .nothingNewer(date: Fixture.yesterday), .ended]).model
        let next = Fixture.run([.began, .found(Fixture.offer, date: Fixture.now), .ended], in: open)
        #expect(next.steps == [.keep(Self.found), .putOff])
        #expect(next.model.window == .answered)
        #expect(next.model.newer == Fixture.next)
    }

    // MARK: - The account

    /// Nothing is fetched before the account is known to be able to replace the app, so no installer ever asks for an
    /// administrator's password.
    @Test func `an account that may not replace Sight fetches nothing`() {
        let refused = Fixture.run([
            .launched, .pressedUpdate, .found(Fixture.offer, date: Fixture.now), .readOffer, .agreed(mayReplace: false),
        ])
        #expect(refused.steps == [.start, .showWindow, .check, .keep(Self.found), .putOff])
        #expect(refused.model.window == .fault(.accountMayNotReplace, Fixture.next))
        #expect(Fixture.run([.pressedDownloadPage], in: refused.model).steps == [.openDownloadPage])
    }

    // MARK: - An update that an earlier run had begun to install

    /// Put off, it would be installed when Sight quits, with nobody having agreed in this run.
    @Test func `an update that is found ready is given up and never put off`() {
        let day = Fixture.run([.launched, .began, .found(Fixture.readyOffer, date: Fixture.now)])
        #expect(day.steps == [.start, .keep(Self.found), .abandon])
        #expect(day.model.newer == Fixture.next)
        let offered: [UpdateModel.Event] = [
            .launched, .pressedUpdate, .found(Fixture.readyOffer, date: Fixture.now),
        ]
        #expect(Fixture.run(offered + [.closedWindow]).steps.suffix(2) == [.closeWindow, .abandon])
        #expect(Fixture.run(offered + [.readOffer, .agreed(mayReplace: false)]).steps.last == .abandon)
        #expect(Fixture.run(offered + [.stopped]).steps.suffix(2) == [.closeWindow, .abandon])
    }

    /// It is here already, so nothing is fetched and nothing is unpacked again.
    @Test func `an update that is found ready is installed when the person agrees`() {
        let agreed = Fixture.run([
            .launched, .pressedUpdate, .found(Fixture.readyOffer, date: Fixture.now), .readOffer,
            .agreed(mayReplace: true),
        ])
        #expect(agreed.steps == [.start, .showWindow, .check, .keep(Self.found), .installAndReopen])
        #expect(agreed.model.session == .working(Fixture.next, .installing))
    }

    // MARK: - Stopping and faults

    @Test func `closing the window while it downloads stops the download`() {
        let stopped = Fixture.run([
            .launched, .pressedUpdate, .found(Fixture.offer, date: Fixture.now), .readOffer, .agreed(mayReplace: true),
            .progressed(.downloading(received: 1, expected: nil)), .closedWindow,
        ])
        #expect(stopped.steps.suffix(2) == [.closeWindow, .cancel])
    }

    /// The updater can have finished the download in the moment the person stopped it. Putting the update off then
    /// would leave it to be installed when Sight quits, so it is abandoned.
    @Test func `an update that is ready after it was stopped is abandoned, not put off`() {
        let stopped = Fixture.run([
            .launched, .pressedUpdate, .found(Fixture.offer, date: Fixture.now), .readOffer, .agreed(mayReplace: true),
            .closedWindow, .progressed(.unpacking), .ready,
        ])
        #expect(stopped.steps.last == .abandon)
        #expect(!stopped.steps.contains(.installAndReopen))
    }

    @Test func `an update that is ready with nobody having agreed is abandoned`() {
        #expect(Fixture.run([.launched, .began, .ready]).steps == [.start, .abandon])
    }

    /// Past the download there is no way back that is worth a button: it is over in a moment, and it was agreed to.
    @Test func `closing the window while it unpacks only closes the window`() {
        let closed = Fixture.run([
            .launched, .pressedUpdate, .found(Fixture.offer, date: Fixture.now), .readOffer, .agreed(mayReplace: true),
            .progressed(.unpacking), .closedWindow, .ready,
        ])
        #expect(closed.steps.suffix(2) == [.closeWindow, .installAndReopen])
    }

    @Test(arguments: [UpdateFault.downloadFailed, .downloadNotSigned, .installFailed])
    func `a fault on the way is said in the window, and trying again asks afresh`(fault: UpdateFault) {
        let failed = Fixture.run([
            .launched, .pressedUpdate, .found(Fixture.offer, date: Fixture.now), .readOffer, .agreed(mayReplace: true),
            .failed(fault), .ended,
        ])
        #expect(failed.model.window == .fault(fault, Fixture.next))
        #expect(Fixture.run([.pressedUpdate], in: failed.model).steps == [.showWindow, .check])
    }

    /// An updater that stops without a word would leave the window waiting for good.
    @Test func `an end with no answer is a fault`() {
        let checked = Fixture.run([.launched, .pressedUpdate, .ended])
        #expect(checked.model.window == .fault(.noAnswer, nil))
        let fetched = Fixture.run([
            .launched, .pressedUpdate, .found(Fixture.offer, date: Fixture.now), .readOffer, .agreed(mayReplace: true),
            .ended,
        ])
        #expect(fetched.model.window == .fault(.installFailed, Fixture.next))
        let offered = Fixture.run([.launched, .pressedUpdate, .found(Fixture.offer, date: Fixture.now), .ended])
        #expect(offered.model.window == .fault(.noAnswer, Fixture.next))
    }

    // MARK: - A press while the updater is busy

    @Test func `a press during a daily check waits for that answer and asks no second time`() {
        let pressed = Fixture.run([.launched, .began, .pressedUpdate, .found(Fixture.offer, date: Fixture.now)])
        #expect(pressed.steps == [.start, .showWindow, .keep(Self.found)])
        #expect(pressed.model.session == .offered(Fixture.offer))
    }

    /// The updater drops a check that it is asked for before the last one has ended, so the model holds it until then.
    @Test func `a press while the last check is ending asks when it has ended`() {
        let pressed = Fixture.run([.launched, .began, .nothingNewer(date: Fixture.now), .pressedUpdate])
        #expect(pressed.steps == [.start, .keep(Self.answered), .showWindow])
        #expect(Fixture.run([.ended], in: pressed.model).steps == [.check])
        #expect(Fixture.run([.closedWindow, .ended], in: pressed.model).steps == [.closeWindow])
    }

    @Test func `a second press brings the window to the front and changes nothing`() {
        let offered = Fixture.run([.launched, .pressedUpdate, .found(Fixture.offer, date: Fixture.now)]).model
        let again = Fixture.run([.pressedUpdate], in: offered)
        #expect(again.steps == [.showWindow])
        #expect(again.model == offered)
    }

    @Test func `a press after the window was closed shows how far the update is`() {
        let closed = Fixture.run([
            .launched, .pressedUpdate, .found(Fixture.offer, date: Fixture.now), .readOffer, .agreed(mayReplace: true),
            .progressed(.unpacking), .closedWindow,
        ]).model
        let again = Fixture.run([.pressedUpdate], in: closed)
        #expect(again.steps == [.showWindow])
        #expect(again.model.window == .live)
    }

    // MARK: - What is remembered from an earlier run

    @Test func `a remembered version that runs by now is no longer newer`() {
        let updated = UpdateAnswer(date: Fixture.yesterday, newest: Fixture.running)
        #expect(Fixture.model(answer: updated).newer == nil)
        let older = UpdateAnswer(date: Fixture.yesterday, newest: Fixture.release("0.9.0", 2))
        #expect(Fixture.model(answer: older).newer == nil)
        #expect(Fixture.model(answer: Self.found).newer == Fixture.next)
    }

    /// Going back to an older version by hand: the last answer still names the newer one.
    @Test func `an answer names the newest version, whatever ran when it came`() throws {
        let day = Fixture.run([.launched, .began, .nothingNewer(date: Fixture.now)]).model
        let kept = try #require(day.answer)
        let older = Fixture.setup(running: Fixture.release("0.9.0", 2))
        #expect(Fixture.model(older, answer: kept).newer == Fixture.running)
    }

    /// The updater compares the same number, so this cannot come from it; it must not be offered if it does.
    @Test func `a version that is not newer is never offered`() {
        for release in [Fixture.running, Fixture.release("9.0.0", 2)] {
            let offer = UpdateOffer(release: release, notes: Fixture.notes)
            let found = Fixture.run([.launched, .pressedUpdate, .found(offer, date: Fixture.now)])
            #expect(found.steps.last == .putOff)
            #expect(found.model.window == .answered)
            #expect(found.model.newer == nil)
        }
    }

    @Test func `an answer reads back as it was kept`() throws {
        let data = try JSONEncoder().encode(Self.found)
        #expect(try JSONDecoder().decode(UpdateAnswer.self, from: data) == Self.found)
    }
}
