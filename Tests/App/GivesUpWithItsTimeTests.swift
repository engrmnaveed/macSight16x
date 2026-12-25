// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// That a test over scripted parts ends once it is given up, whatever it waits for. Else a single one that fails would
/// hold up the run for as long as whoever runs it allows.
@Suite(.timeLimit(.minutes(5)))
struct GivesUpWithItsTimeTests {
    /// What a test can wait for that never comes.
    enum Hang: CaseIterable, Sendable {
        case stepNeverAsked, heldStep, loopNeverBegun, heldMinute, nothingSleeps, clockNeverMoved, heldPages
        /// The parts are made only after the test was given up.
        case madeLater

        func wait() async {
            let parts = ScriptedParts()
            switch self {
            case .stepNeverAsked:
                await parts.reached(.closeStore)
            case .heldStep:
                parts.hold(.openStore)
                await LiveWiring(parts: parts).start()
            case .loopNeverBegun:
                await parts.minute()
            case .heldMinute:
                await LiveWiring(parts: parts).start()
                parts.hold(.writeWhatWaits)
                await parts.minute()
            case .nothingSleeps:
                await parts.clock.somethingSleeps(times: 2)
            case .clockNeverMoved:
                // In a task of its own, as the wiring's: that one is not cancelled with the test.
                await Task { try? await parts.clock.sleep(until: .seconds(1)) }.value
            case .heldPages:
                parts.pageHold.hold()
                await LiveWiring(parts: parts).start()
            case .madeLater:
                while !Task.isCancelled {
                    await Task.yield()
                }
                await ScriptedParts().reached(.closeStore)
            }
        }
    }

    @Test(arguments: Hang.allCases)
    func `a test that waits for what never comes ends once it is given up`(hang: Hang) async throws {
        let test = try #require(Test.current)
        let run = Task {
            try await GivesUpWithItsTime().provideScope(for: test, testCase: nil) { await hang.wait() }
        }
        await letOthersRun()
        run.cancel()
        try await run.value
    }
}
