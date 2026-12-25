// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import Testing

/// The event that says the first pass over the signatures is over (M2-29): once in a stream, last of its look, never
/// inside a run, and again right after the marker of a resync; each rule kept by one stream and broken by another.
extension ProcessStreamAuditTests {
    static func ended(_ seconds: TimeInterval) -> ProcessEvent {
        .firstPassEnded(at(seconds))
    }

    /// A stream with one process running at 0, before anything else is told.
    static let opened: [ProcessEvent] = [.appeared(running(root, last: 0)), .resynchronized]

    @Test func `a stream says the first pass is over after a look's events, or right after its opening`() {
        let new = Self.running(Self.tool, parent: Self.root, first: 5, last: 5)
        #expect(Self.rules(Self.opened + [.appeared(new), Self.ended(5), .exited(Self.gone(new, at: 10))]).isEmpty)
        #expect(Self.rules(Self.opened + [Self.ended(0), .appeared(new)]).isEmpty)
        // Before the first look the opening is the marker alone; a look with nothing in it may end the pass.
        #expect(Self.rules([.resynchronized, Self.ended(0)]).isEmpty)
        // A gap that starts at its moment is the next look's.
        #expect(Self.rules(Self.opened + [Self.ended(5), Self.gap(5, 10, .fellBehind)]).isEmpty)
    }

    @Test func `it is told once, and never inside a run`() {
        #expect(Self.rules(Self.opened + [Self.ended(5), Self.ended(10)]) == [.firstPassEnded(.toldTwice)])
        #expect(Self.rules(Self.opened + [Self.ended(5), Self.ended(5)]) == [.firstPassEnded(.toldTwice)])
        #expect(Self.rules([Self.ended(0)] + Self.opened) == [.firstPassEnded(.insideRun)])
        #expect(Self.rules(Self.opened + [Self.fellBehind(0, 5), Self.ended(5), .resynchronized]) == [
            .firstPassEnded(.insideRun),
        ])
    }

    @Test func `nothing of its look comes after it; a provider with exact times has no looks`() {
        let new = Self.running(Self.tool, parent: Self.root, first: 5, last: 5)
        #expect(Self.rules(Self.opened + [Self.ended(5), .appeared(new)]) == [
            .firstPassEnded(.eventOfItsLookAfterIt),
        ])
        #expect(Self.rules(Self.opened + [.appeared(new), Self.ended(5), .exited(Self.gone(new, at: 5))]) == [
            .firstPassEnded(.eventOfItsLookAfterIt),
        ])
        let exact: [ProcessEvent] = [
            .appeared(Self.exact(Self.running(Self.root, last: 0))), .resynchronized, Self.ended(5),
            .appeared(Self.exact(new)),
        ]
        #expect(Self.rules(exact, .demo).isEmpty)
    }

    @Test func `its moment never goes back, behind an event, a gap's end or what a run carried`() {
        let new = Self.running(Self.tool, parent: Self.root, first: 5, last: 5)
        #expect(Self.rules(Self.opened + [.appeared(new), Self.ended(4)]) == [
            .timeWentBack(.eventBeforeEarlierEvent),
        ])
        #expect(Self.rules(Self.opened + [Self.gap(0, 10), Self.ended(9)]) == [.timeWentBack(.eventBeforeGapEnd)])
        #expect(Self.rules([.appeared(Self.running(Self.root, last: 3)), .resynchronized, Self.ended(2)]) == [
            .timeWentBack(.eventBeforeEarlierEvent),
        ])
        // What follows is held to its moment in turn.
        #expect(Self.rules(Self.opened + [Self.ended(10), .appeared(new)]) == [
            .timeWentBack(.eventBeforeEarlierEvent),
        ])
    }

    @Test func `a resync, which may have thrown it away, is followed by it again at once`() {
        let new = Self.running(Self.tool, parent: Self.root, first: 15, last: 15)
        let restated: [ProcessEvent] = [.appeared(Self.running(Self.root, last: 10)), .resynchronized]
        let told = Self.opened + [Self.ended(5), Self.fellBehind(5, 10)] + restated
        #expect(Self.rules(told + [Self.ended(10), .appeared(new)]).isEmpty)
        #expect(Self.rules(told + [.appeared(new)]) == [.firstPassEnded(.notToldAgain)])
        #expect(Self.rules(told + [.appeared(new), Self.ended(15)]) == [.firstPassEnded(.notToldAgain)])
        // Once behind again before it could be told, the next resync's marker owes it.
        #expect(Self.rules(told + [Self.fellBehind(10, 20)] + restated + [Self.ended(20)]).isEmpty)
        #expect(Self.rules(told + [Self.fellBehind(10, 20)] + restated + [Self.gap(20, 25, .fellBehind)]) == [
            .firstPassEnded(.notToldAgain),
        ])
        // A stream not told before the resync owes nothing, and may be told then or later.
        let untold = Self.opened + [Self.fellBehind(0, 10)] + restated
        #expect(Self.rules(untold + [.appeared(new), Self.ended(15)]).isEmpty)
        #expect(Self.rules(untold + [Self.ended(10), .appeared(new)]).isEmpty)
    }
}
