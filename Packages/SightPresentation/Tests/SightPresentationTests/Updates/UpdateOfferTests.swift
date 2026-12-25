// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightPresentation
import Testing

/// A press on an offer that nobody can have read. "Try again" and "Update and reopen" are both on Return: held, or
/// pressed twice, it must not begin an update the moment there is one.
@Suite(.hangCeiling)
struct UpdateOfferTests {
    private typealias Fixture = UpdateFixtures

    @Test(arguments: [Fixture.offer, Fixture.readyOffer], [true, false])
    func `an offer takes a press half a second after it was shown`(offer: UpdateOffer, mayReplace: Bool) {
        func press(after wait: TimeInterval) -> UpdateModel.Event {
            .agreed(mayReplace: mayReplace, date: Fixture.now.addingTimeInterval(wait))
        }
        let found = Fixture.run([.launched, .pressedUpdate, .found(offer, date: Fixture.yesterday)]).model
        let shown = Fixture.run([.sawOffer], in: found)
        #expect(shown.steps.isEmpty)
        // It was found long ago, and the window has not said that it draws it.
        #expect(!found.isArmed(at: Fixture.now))
        #expect(Fixture.run([press(after: 0)], in: found).steps.isEmpty)
        for wait in [0, 0.1, 0.49] {
            let pressed = Fixture.run([press(after: wait)], in: shown.model)
            #expect(pressed.steps.isEmpty && pressed.model == shown.model, "\(wait) s")
            #expect(!shown.model.isArmed(at: Fixture.now.addingTimeInterval(wait)))
        }
        // An hour back is a clock that was set: how long the offer was there nobody knows, and the button works.
        for wait in [0.5, 60, -3600] {
            #expect(shown.model.isArmed(at: Fixture.now.addingTimeInterval(wait)))
            #expect(Fixture.run([press(after: wait)], in: shown.model).steps.count == 1, "\(wait) s")
        }
    }

    /// The window says that it drew an offer when the model asks for it, and makes the page again as the button begins
    /// to be taken. With the one missing the button would never work, and with the other not before the next minute.
    @Test func `the window hears of an offer that it has to say was drawn, and of when to draw again`() {
        let checking = Fixture.run([.launched, .pressedUpdate]).model
        // The window came to the front with "Checking…" in it. That was no offer yet.
        let found = Fixture.run([.sawOffer, .found(Fixture.offer, date: Fixture.now)], in: checking).model
        let shown = Fixture.run([.sawOffer], in: found).model
        let agreed = Fixture.run([.readOffer, .agreed(mayReplace: true)], in: found).model
        let closed = Fixture.run([.closedWindow], in: found).model
        #expect([checking, found, shown, agreed, closed].map(\.isOfferNew) == [false, true, false, false, false])
        #expect([checking, found, agreed, closed].map(\.armsAt) == [nil, nil, nil, nil])
        #expect(shown.armsAt == Fixture.now.addingTimeInterval(UpdateModel.armsAfter))
        // The page of that moment is another one, and it is the first that is.
        for (wait, isArmed) in [(0.49, false), (0.5, true)] {
            let time = Fixture.now.addingTimeInterval(wait)
            #expect(shown.windowContent(now: time, formatter: Fixture.formatter)?.isArmed == isArmed, "\(wait) s")
        }
    }

    /// A daily check finds a newer version while the window is closed: nobody has to be shown anything.
    @Test func `an offer that no window shows is not waited for`() {
        let model = Fixture.run([.launched, .began, .found(Fixture.offer, date: Fixture.now)]).model
        #expect(!model.isOfferNew && model.armsAt == nil)
    }

    /// A window behind others, or in the Dock, has drawn the offer and shown it to nobody.
    @Test func `a window that comes to the front has its offer read again`() {
        let offered: [UpdateModel.Event] = [
            .launched, .pressedUpdate, .found(Fixture.offer, date: Fixture.now), .readOffer,
        ]
        let front = Fixture.run(offered + [.pressedUpdate, .sawOffer]).model
        #expect(!front.isArmed(at: Fixture.now))
        #expect(front.isArmed(at: Fixture.now.addingTimeInterval(UpdateModel.armsAfter)))
    }

    /// Another offer has to be read too: that the one before it was says nothing of this one.
    @Test func `the next offer is not taken for the one that was read`() {
        let next = Fixture.run([
            .launched, .pressedUpdate, .found(Fixture.offer, date: Fixture.now), .readOffer, .closedWindow, .ended,
            .pressedUpdate, .found(Fixture.offer, date: Fixture.now),
        ]).model
        #expect(!next.isArmed(at: Fixture.now))
        #expect(Fixture.run([.agreed(mayReplace: true)], in: next).steps.isEmpty)
        #expect(Fixture.run([.readOffer, .agreed(mayReplace: true)], in: next).steps == [.download])
    }

    @Test func `an offer can be left at once`() {
        let found = Fixture.run([.launched, .pressedUpdate, .found(Fixture.offer, date: Fixture.now)]).model
        #expect(Fixture.run([.closedWindow], in: found).steps == [.closeWindow, .putOff])
        #expect(Fixture.run([.sawOffer, .closedWindow], in: found).steps == [.closeWindow, .putOff])
    }
}
