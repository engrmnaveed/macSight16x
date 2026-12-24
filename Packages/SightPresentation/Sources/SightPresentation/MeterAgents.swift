// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain

/// Asks how many agents and bots run now, for the meter's last row, without the meter ever waiting for the answer.
///
/// The vitals must stay live whatever the source of sessions does (docs/engineering/views.md §6.3). So a picture takes
/// the last answer (`reading(at:)`), and each wakeup asks for the next one (`ask(at:)`): one question at a time, and
/// none while one is out. An answer that is not what the last picture was given is told at once (`onChange`), so the
/// row is not a wakeup late. Once a question has been out longer than `limit`, how many run is not known.
@MainActor
final class MeterAgents {
    /// How many run now, or why that is not known: the source is not observing, say.
    typealias Count = @Sendable () async -> Observed<RunningAgents>

    /// How long a question may be out before the last answer no longer stands, in seconds: as long as a read of the
    /// Agents page may take.
    static let limit: TimeInterval = 10

    /// Told that the answer that just came is not what the last picture was given.
    var onChange: (() -> Void)?

    /// Who is asked, or `nil` where nothing counts agents.
    private var count: Count?
    /// The number of the source asked, so that an answer of one before it is not taken.
    private var source = 0
    private var answer = Observed<RunningAgents>.unknown(.notReported)
    /// When the question that is out was asked, or `nil` while none is.
    private var asked: Date?
    /// What the last picture was given.
    private var given: Observed<RunningAgents>?

    /// Counts by `count` from now on, or not at all. Nothing an earlier source said, or says still, is kept.
    func setSource(_ count: Count?) {
        source += 1
        self.count = count
        answer = .unknown(.notReported)
        asked = nil
    }

    /// What a picture made at `moment` shows, or `nil` where nothing counts agents.
    func reading(at moment: Date) -> Observed<RunningAgents>? {
        given = count == nil ? nil : isOverdue(at: moment) ? .unknown(.notReported) : answer
        return given
    }

    /// Asks for the next picture's, unless a question is out already.
    func ask(at moment: Date) {
        guard let count, asked == nil else { return }
        asked = moment
        let source = source
        Task { [weak self] in
            let answer = await count()
            self?.take(answer, of: source)
        }
    }

    private func take(_ answer: Observed<RunningAgents>, of source: Int) {
        guard source == self.source else { return }
        self.answer = answer
        asked = nil
        if answer != given {
            onChange?()
        }
    }

    /// Whether the question that is out has been out too long. The clock is the Mac's, which can be set back.
    private func isOverdue(at moment: Date) -> Bool {
        asked.map { abs(moment.timeIntervalSince($0)) > Self.limit } ?? false
    }
}
