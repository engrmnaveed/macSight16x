// SPDX-License-Identifier: Apache-2.0

import SightExplain
@testable import SightPresentation
import Testing

/// A newer version that this Mac can't take: what is remembered of it. It is out, so nothing says that Sight is up to
/// date. It can't be installed, so nothing offers it. `UpdateLinesTests` and `UpdateWindowContentTests` have the words.
struct UpdateOutOfReachTests {
    private typealias Fixture = UpdateFixtures

    @Test func `it is remembered with what it needs, and there is nothing to install`() {
        let day = Fixture.run([
            .launched, .began, .outOfReach(Fixture.next, Fixture.obstacle, date: Fixture.now), .ended,
        ])
        let answer = UpdateAnswer(date: Fixture.now, newest: Fixture.next, obstacle: Fixture.obstacle)
        #expect(day.steps == [.start, .keep(answer)])
        #expect(day.model.answer == answer)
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
        let kept = UpdateAnswer(date: Fixture.now, newest: Fixture.running, obstacle: Fixture.obstacle)
        #expect(Fixture.model(answer: kept).settingsRow(now: Fixture.now, formatter: Fixture.formatter).text
            == "Version 1.0.0. Up to date. Last checked today at 10:02.")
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
}
