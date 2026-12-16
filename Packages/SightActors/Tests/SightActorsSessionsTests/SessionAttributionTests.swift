// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// What the seam says of one process (`SessionSource.attribution(of:)`): the resolver's answer only once it is worked
/// out for what the stream last said of the process; until then, not yet resolved. Never an answer that is out of date.
@Suite("Session attribution")
struct SessionAttributionTests {
    /// The session an answer names, or `nil` when it is not an answer or names none.
    static func session(_ attribution: SessionAttribution) -> SessionRoot? {
        if case let .answered(answer) = attribution {
            return answer.attribution.session
        }
        return nil
    }

    /// Whether it is an answer of no session.
    static func answeredNone(_ attribution: SessionAttribution) -> Bool {
        if case let .answered(answer) = attribution {
            return answer.attribution.session == nil
        }
        return false
    }

    @Test func `a shell that runs an agent in its place is not yet resolved until its moment is, never the old answer`() {
        var driver = SeamDriver()
        let shell = driver.world.start(700, .shell)
        driver.run()
        #expect(Self.answeredNone(driver.seam.attribution(of: shell)))
        driver.world.tick()
        driver.world.exec(shell, .agent)
        driver.run(settling: false)
        #expect(driver.seam.attribution(of: shell) == .notYetResolved)
        driver.seam.settle()
        #expect(Self.session(driver.seam.attribution(of: shell)) == engineRoot(shell))
    }

    @Test func `inside a provider's resync, what the resync restates is not yet resolved until its marker`() throws {
        var driver = SeamDriver()
        let shell = driver.world.start(700, .shell)
        let other = driver.world.start(710, .shell)
        driver.run()
        let from = driver.world.time
        driver.world.tick(3)
        let gap = try #require(ObservationGap(from: from, to: driver.world.time, reason: .subscriberFellBehind))
        driver.send(.gap(gap))
        #expect(driver.seam.attribution(of: shell) == .notYetResolved)
        driver.world.exec(shell, .agent)
        for key in [shell, other] {
            if let record = driver.world.records[key] {
                driver.send(.appeared(record))
            }
        }
        #expect(driver.seam.attribution(of: shell) == .notYetResolved)
        #expect(driver.seam.attribution(of: other) == .notYetResolved)
        driver.send(.resynchronized)
        #expect(Self.session(driver.seam.attribution(of: shell)) == engineRoot(shell))
        #expect(Self.answeredNone(driver.seam.attribution(of: other)))
    }

    @Test func `while a second opening waits, a process it reports is not yet resolved, and so is one it does not`() {
        var driver = SeamDriver()
        let old = driver.world.start(700, .shell)
        driver.run()
        driver.seam.beginOpening(after: .sourceFailed)
        driver.world.tick(10)
        let new = ProcessKey(pid: 720, startMicroseconds: EngineWorld.boot + 900_000)
        let record = ObservedProcess(
            key: new, source: .demo, parent: .known(EngineWorld.launchd), ownerUserID: .known(501),
            executablePath: EngineProgram.agent.path, name: .unknown(.notReported), signing: EngineProgram.agent.signing,
            workingDirectory: .unknown(.notReported), responsible: .unknown(.notReported),
            firstSeen: driver.world.time, lastSeen: driver.world.time, exit: nil
        )
        driver.send(.appeared(record))
        driver.send(.resynchronized)
        #expect(driver.seam.isInRun)
        #expect(driver.seam.attribution(of: new) == .notYetResolved)
        #expect(driver.seam.attribution(of: old) == .notYetResolved)
        #expect(driver.seam.attribution(of: SessionFixture.key(999)) == .notYetSeen)
        // The new stream's first event after the marker: observing resumed.
        driver.world.tick()
        driver.world.start(730, .shell)
        driver.run()
        #expect(Self.session(driver.seam.attribution(of: new)) == engineRoot(new))
    }

    @Test func `a change of registry file makes every running process not yet resolved until its moment ends`() {
        var driver = SeamDriver()
        driver.seam.replaceRecognizer(EngineRegistry.matcher(sequence: 1, other: false))
        let other = driver.world.start(710, .otherAgent)
        let shell = driver.world.start(711, .shell, parent: other)
        driver.run()
        #expect(Self.answeredNone(driver.seam.attribution(of: other)))
        driver.seam.replaceRecognizer(EngineRegistry.matcher(sequence: 2, other: true))
        #expect(driver.seam.attribution(of: other) == .notYetResolved)
        #expect(driver.seam.attribution(of: shell) == .notYetResolved)
        driver.seam.settle()
        #expect(Self.session(driver.seam.attribution(of: other)) == engineRoot(other, EngineRegistry.otherAgent))
        #expect(Self.session(driver.seam.attribution(of: shell)) == engineRoot(other, EngineRegistry.otherAgent))
    }
}
