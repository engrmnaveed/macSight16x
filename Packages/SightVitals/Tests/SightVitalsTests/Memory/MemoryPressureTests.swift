// SPDX-License-Identifier: Apache-2.0

import Dispatch
import Foundation
import SightCore
@testable import SightVitals
import Testing

struct MemoryPressureTests {
    @Test func `the states are numbered as the metric documents`() {
        #expect(MemoryPressure.normal.rawValue == 0)
        #expect(MemoryPressure.warning.rawValue == 1)
        #expect(MemoryPressure.critical.rawValue == 2)
        #expect(MemoryPressure.allCases.count == 3)
    }

    /// An event that names these levels.
    static func event(naming levels: [MemoryPressure]) -> DispatchSource.MemoryPressureEvent {
        DispatchSource.MemoryPressureEvent(levels.map { level -> DispatchSource.MemoryPressureEvent in
            switch level {
            case .normal: .normal
            case .warning: .warning
            case .critical: .critical
            }
        })
    }

    @Test(arguments: MemoryPressure.allCases)
    func `an event naming one level reports that level`(level: MemoryPressure) {
        #expect(MemoryPressure.reported(by: Self.event(naming: [level])) == .known(level))
    }

    @Test(arguments: [
        [],
        [MemoryPressure.normal, .warning],
        [.warning, .critical],
        [.normal, .critical],
        [.normal, .warning, .critical],
    ])
    func `an event naming no level or several leaves the level unknown`(levels: [MemoryPressure]) {
        #expect(MemoryPressure.reported(by: Self.event(naming: levels)) == .unknown(.notReported))
    }

    @Test func `the level is unknown until the first event, then follows each event`() {
        let level = MemoryPressureLevel()
        #expect(level.current == .unknown(.notReported))

        level.record(.warning)
        #expect(level.current == .known(.warning))
        level.record(.critical)
        #expect(level.current == .known(.critical))
        level.record([.warning, .normal])
        #expect(level.current == .unknown(.notReported))
        level.record(.normal)
        #expect(level.current == .known(.normal))
    }

    @Test func `watchers start and stop on this Mac`() {
        // Starting registers with the system and stopping cancels the registration; neither may fail or trap. A new
        // watcher has a level only if the Mac's level changed in the moment since it started.
        for _ in 0 ..< 3 {
            let watcher = MemoryPressureWatcher()
            switch watcher.current {
            case .unknown(.notReported), .known: break
            case .unknown(.notCovered): Issue.record("A watcher covers pressure.")
            }
        }
    }

    @Test func `the state codes as its number`() throws {
        let data = try JSONEncoder().encode([MemoryPressure.warning])
        #expect(String(bytes: data, encoding: .utf8) == "[1]")
        #expect(try JSONDecoder().decode([MemoryPressure].self, from: data) == [.warning])
    }
}
