// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightPresentation
import Testing

/// A press on an offer that nobody can have read. "Try again" and "Update and reopen" are both on Return: held, or
/// pressed twice, it must not begin an update the moment there is one.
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
