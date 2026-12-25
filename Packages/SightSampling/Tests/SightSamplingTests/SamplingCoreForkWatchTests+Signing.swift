// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightSampling
import Testing

/// What a round says of signatures. It reads a few processes only, so one it told of could be told before the one
/// above it, which that round did not read (`SigningFromTheTopTests`; M2-29, N4).
extension SamplingCoreForkWatchTests {
    /// The one below is among those the round reads, the one above is not, and both had their signature read since
    /// the last look.
    @Test func `a round tells no signature that no look has told, and keeps those that one has`() {
        let (shell, above, below) = (Fixture.key(10), Fixture.key(11, started: 2), Fixture.key(12, started: 3))
        func facts(folder: String = "/Volumes/Projects/example") -> [ProcessFacts] {
            var lowest = Fixture.facts(below, parent: above, program: "agent")
            lowest.workingDirectory = .known(ObservedString(folder))
            return [Fixture.facts(shell), Fixture.facts(above, parent: shell, program: "agent"), lowest]
        }
        let read = Dictionary(uniqueKeysWithValues: [above, below].map { key in
            (key, SignatureReading(identity: Fixture.signing("agent"), path: ObservedString("/opt/example/bin/agent")))
        })
        let watch = ScriptedForkWatch(alive: [shell, above, below])
        var driver = CoreDriver()
        driver.core.setProcessAttention(Attention(isWatched: false, focus: [shell]), at: .zero)
        driver.look(at: 0, facts())
        driver.round(at: 0.02, processes: ScriptedProcesses(list: Fixture.list(facts())), watch: watch)
        var reader = ProcessSubscriber(1, in: &driver)
        reader.take(from: &driver)

        let moved = facts(folder: "/Volumes/Projects/other")
        driver.round(
            at: 0.3, processes: ScriptedProcesses(list: Fixture.list(moved)), watch: watch,
            notices: [.execed(below)], signatures: read
        )
        #expect(reader.take(from: &driver).map(\.summary) == ["changed 12"])
        #expect(driver.core.state.running[below]?.signing.isKnown == false)

        driver.look(at: 5, moved, signatures: read)
        #expect(reader.take(from: &driver).map(\.summary) == ["changed 11", "changed 12"])
        #expect(driver.core.state.running[below]?.signing.isKnown == true)

        driver.round(
            at: 5.3, processes: ScriptedProcesses(list: Fixture.list(facts())), watch: watch,
            notices: [.execed(below)], signatures: read
        )
        #expect(reader.take(from: &driver).map(\.summary) == ["changed 12"])
        #expect(driver.core.state.running[below]?.signing == .known(Fixture.signing("agent")))
        #expect(reader.audit.violations.isEmpty)
    }
}
