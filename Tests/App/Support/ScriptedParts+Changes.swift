// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What the tests of a change of the lists begin with.
extension ScriptedParts {
    /// The wiring after a start that came to its end, with a store that knows its time, so that each minute has jobs.
    func running() async -> LiveWiring<ScriptedParts> {
        know(Date(timeIntervalSince1970: 1_766_664_000))
        let wiring = LiveWiring(parts: self)
        await wiring.start()
        await reached(.pullEachMinute)
        return wiring
    }

    /// A change that is asked for, and whose reading does not come back. It is still waited for.
    func hangingChange(of wiring: LiveWiring<ScriptedParts>) async -> Task<Bool, Never> {
        let before = readings
        hold(.readLists)
        let change = Task { await wiring.listsChanged() }
        await reached(.readLists, times: before + 1)
        // One waits for the reading, and one for the answer.
        await clock.somethingSleeps(times: 2)
        return change
    }

    /// Passes the thirty seconds that a change is waited for, and gives its answer once its try is over too. The two
    /// have the same limit, and lists that a test lets come between them would still be in time.
    func answerInTime(to change: Task<Bool, Never>, of wiring: LiveWiring<ScriptedParts>) async -> Bool {
        clock.pass(.seconds(30))
        let answer = await change.value
        while await wiring.turnsUnderWay > 0, !Task.isCancelled {
            await letOthersRun()
        }
        return answer
    }

    /// Comes back once the pages were told this last. How often they were is not said by anything: whoever asks while
    /// they are being told shares the next telling.
    func toldLast(_ hold: LiveHold?) async {
        while toldOfHold.last != .some(hold), !Task.isCancelled {
            await letOthersRun()
        }
    }

    /// What the pages were told, each only where it was something else than before.
    var toldInTurn: [LiveHold?] {
        toldOfHold.reduce(into: []) { told, hold in
            if told.last != .some(hold) {
                told.append(hold)
            }
        }
    }

    /// How often the lists were read.
    var readings: Int {
        asked.count { $0 == .readLists }
    }

    /// Whether what connects may be written, by what was said of that last.
    var mayWrite: Bool {
        asked.last { $0 == .holdWriting || $0 == .goOnWriting } != .holdWriting
    }
}
