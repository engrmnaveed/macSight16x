// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

extension SessionEngineCostTests {
    static let places = ProviderStream.openRecordLimit + ProcessTableState.defaultExitedLimit

    /// What an event takes when everything a stream may hold is replaced at one moment by as much, and after it: with a
    /// memory that has room for one lot, which lets go of the other, and with room for both, which lets go of none.
    /// What they hold is in `SessionEngineRoomCostTests`.
    @Test(arguments: [places, 2 * places])
    func `the time of an event as everything is replaced at one moment, and after it`(room: Int) {
        var storm = ReplacedAtOnce()
        let before = storm.eventsBefore
        let replaced = storm.world.events.count
        // Afterwards, one event a moment: a program starts, and at the next moment it exits. There is room for one.
        storm.world.exit(storm.last)
        for index in 0 ..< 1000 {
            storm.world.tick()
            let key = storm.world.start(Int32(50 + index % 400), .curl, parent: storm.agent)
            storm.world.tick()
            storm.world.exit(key)
        }
        let events = storm.world.events
        var limits = SessionEngineLimits()
        limits.memoryCapacity = room
        var engine = Engine.fixture(limits: limits)
        events[..<before].forEach { engine.apply($0) }
        engine.settle()
        let took = ContinuousClock().measure {
            events[before ..< replaced].forEach { engine.apply($0) }
            engine.settle()
        } / .nanoseconds(1) / Double(replaced - before)
        let after = Self.oneEventAMoment(&engine, events[replaced...])
        print(
            "Session engine with \(room) places in its memory: \(took) ns an event as all is replaced at one moment,",
            "\(after) ns one after it; let go", engine.memory.evictions
        )
        #expect((engine.memory.evictions == 0) == (room > Self.places))
    }
}
