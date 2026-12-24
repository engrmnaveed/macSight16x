// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
@testable import SightPresentation
import Testing

/// A newer version that this copy can't take: what is remembered of it, and for how long it is said. It is out, so
/// nothing says that Sight is up to date. It can't be installed, so nothing offers it. `UpdateLinesTests` and
/// `UpdateWindowContentTests` have the words.
struct UpdateOutOfReachTests {
    private typealias Fixture = UpdateFixtures

    private func row(_ model: UpdateModel) -> String {
        model.settingsRow(now: Fixture.now, formatter: Fixture.formatter).text
    }

    @Test func `it is remembered with what it needs, and there is nothing to install`() {
        let day = Fixture.run([
            .launched, .began, .outOfReach(Fixture.next, Fixture.obstacle, date: Fixture.now), .ended,
        ])
        #expect(day.steps == [.start, .keep(Fixture.outOfReach())])
        #expect(day.model.answer == Fixture.outOfReach())
        // The menus offer the newest that can be had, so it never stands there.
        #expect(day.model.answer?.newest == Fixture.running)
        #expect(day.model.newer == nil)
        #expect(day.model.window == nil)
        #expect(day.model.session == .none)
    }

    /// Another version of Sight reads what this one kept. Once the person has that release, nothing stands in the way.
    @Test func `one that is not newer is nothing newer`() {
        let same = Fixture.run([
            .launched, .began, .outOfReach(Fixture.running, Fixture.obstacle, date: Fixture.now),
        ])
        #expect(same.model.answer == UpdateAnswer(date: Fixture.now, newest: Fixture.running))
        let has = Fixture.model(Fixture.setup(running: Fixture.next), answer: Fixture.outOfReach())
        #expect(row(has) == "Version 1.0.1. Up to date. Last checked today at 10:02.")
    }

    /// The person updated macOS since, or another release came out that runs here.
    @Test func `the next find offers it again`() {
        let next = Fixture.run([
            .launched, .began, .outOfReach(Fixture.next, Fixture.obstacle, date: Fixture.yesterday), .ended,
            .began, .found(Fixture.offer, date: Fixture.now), .ended,
        ])
        #expect(next.model.answer == UpdateAnswer(date: Fixture.now, newest: Fixture.next))
        #expect(next.model.newer == Fixture.next)
    }

    // MARK: - In a later run

    /// What an answer that was kept says on a Mac whose macOS is another by now, and in another version of Sight.
    struct Later: Sendable {
        let obstacle: UpdateObstacle
        let macOS: String
        var running = UpdateFixtures.running
        /// What stands before "Last checked", or `nil` where only that is said.
        let said: String?
    }

    @Test(arguments: [
        // With a number it is this Mac's macOS that counts, whatever it was when the list was asked.
        Later(obstacle: Fixture.obstacle, macOS: "26.4.0", said: "Version 1.0.1 needs macOS 27 or later."),
        Later(obstacle: Fixture.obstacle, macOS: "26.10.0", said: "Version 1.0.1 needs macOS 27 or later."),
        Later(obstacle: Fixture.obstacle, macOS: "27.0.0", said: nil),
        Later(obstacle: Fixture.obstacle, macOS: "28.1.0", said: nil),
        Later(
            obstacle: .needsOlderMacOS(upTo: UpdateMacOS("26.3")), macOS: "26.5.0",
            said: "Version 1.0.1 needs macOS 26.3 or earlier."
        ),
        Later(obstacle: .needsOlderMacOS(upTo: UpdateMacOS("26.3")), macOS: "26.3.0", said: nil),
        // Without one nothing can be compared, so it holds on the macOS it was said on.
        Later(
            obstacle: .needsNewerMacOS(from: nil), macOS: "26.4.0",
            said: "Version 1.0.1 needs a newer version of macOS."
        ),
        Later(obstacle: .needsNewerMacOS(from: nil), macOS: "26.4.1", said: nil),
        Later(
            obstacle: .needsOlderMacOS(upTo: nil), macOS: "26.4.0",
            said: "Version 1.0.1 needs an older version of macOS."
        ),
        Later(obstacle: .needsOlderMacOS(upTo: nil), macOS: "26.5.0", said: nil),
        // No Mac changes its chip.
        Later(obstacle: .needsAppleSilicon, macOS: "28.0.0", said: "Version 1.0.1 needs a Mac with Apple silicon."),
        // Nobody knows why, so another macOS or another version of Sight may do.
        Later(
            obstacle: .notSaid, macOS: "26.4.0",
            said: "Version 1.0.1 is available, but Sight can't install it by itself."
        ),
        Later(obstacle: .notSaid, macOS: "27.0.0", said: nil),
        Later(obstacle: .notSaid, macOS: "26.4.0", running: Fixture.release("0.9.9", 2), said: nil),
    ])
    func `what stood in the way is compared with this Mac when it is shown`(later: Later) {
        // An older version than the one that asked has that one to go to, which is not what this is about.
        let answer = UpdateAnswer(
            date: Fixture.now, newest: later.running, beyond: Fixture.outOfReach(later.obstacle).beyond
        )
        let setup = Fixture.setup(running: later.running, macOS: Fixture.system(later.macOS))
        let model = Fixture.model(setup, answer: answer)
        let words = [UpdateText.version(later.running), later.said, "Last checked today at 10:02."]
        #expect(row(model) == words.compactMap(\.self).joined(separator: " "))
        #expect(model.newer == nil)
        #expect(model.menuLine?.text == "Check for updates…")
        #expect(model.glanceLine == nil)
    }

    /// The list names a release that this copy can take, and one newer still that it can't. Once the first one runs, a
    /// newer one is known to be out, and the day's check is not repeated.
    @Test func `after an update Sight is not up to date while a newer one was left out`() {
        let offer = UpdateOffer(release: Fixture.next, notes: Fixture.notes, beyond: Fixture.later)
        let before = Fixture.run([.launched, .pressedUpdate, .found(offer, date: Fixture.now)])
        #expect(before.model.newer == Fixture.next)
        #expect(row(before.model) == "Version 1.0.0. Version 1.0.1 is available.")
        let after = Fixture.model(Fixture.setup(running: Fixture.next), answer: before.model.answer)
        #expect(row(after) == "Version 1.0.1. Last checked today at 10:02.")
        #expect(after.newer == nil)
        // With nothing newer still in the list it is, as before.
        let plain = Fixture.run([.launched, .began, .found(Fixture.offer, date: Fixture.now)]).model
        #expect(row(Fixture.model(Fixture.setup(running: Fixture.next), answer: plain.answer))
            == "Version 1.0.1. Up to date. Last checked today at 10:02.")
    }
}
