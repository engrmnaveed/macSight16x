// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain

/// Asks how many agents and bots run now, for the meter's last row, without the meter ever waiting for the answer.
///
/// The vitals must stay live whatever the source of sessions does (docs/engineering/views.md §6.3). So a picture takes
/// the last answer (`reading(at:)`), and each wakeup asks for the next one (`ask()`): one question at a time, and none
/// while one is out. An answer that is not what the last picture was given is told at once (`onChange`), so the row is
/// not a wakeup late. An answer stands for `limit` after it came. After that how many run is not known, whether the
/// source is slow or nobody asked it, as while the Mac slept.
@MainActor
final class MeterAgents {
    /// How many run now, or why that is not known: the source is not observing, say.
    typealias Count = @Sendable () async -> Observed<RunningAgents>

    /// How long an answer stands, in seconds: twice the time between two questions while the vitals are not watched.
    static let limit: TimeInterval = 10

    /// Told that the answer that just came is not what the last picture was given.
    var onChange: (() -> Void)?

    /// Who is asked, or `nil` where nothing counts agents.
    private var count: Count?
    /// The number of the source asked, so that an answer of one before it is not taken.
    private var source = 0
    private(set) var question: Task<Void, Never>?
    /// The last answer and when it came, or `nil` while there is none.
    private var last: (answer: Observed<RunningAgents>, came: Date)?
    /// What the last picture was given.
    private var given: Observed<RunningAgents>?
    private let now: @Sendable () -> Date

    /// Asks nobody yet. `now` dates the answers, by the clock the pictures are made by.
    init(now: @escaping @Sendable () -> Date) {
        self.now = now
    }

    /// Counts by `count` from now on, or not at all. Nothing an earlier source said, or says still, is kept.
    func setSource(_ count: Count?) {
        source += 1
        self.count = count
        last = nil
        question = nil
    }

    /// What a picture made at `moment` shows, or `nil` where nothing counts agents.
    func reading(at moment: Date) -> Observed<RunningAgents>? {
        given = count == nil ? nil : standing(at: moment) ?? .unknown(.notReported)
        return given
    }

    /// Asks for the next picture's, unless a question is out already.
    func ask() {
        guard let count, question == nil else { return }
        let source = source
        question = Task { [weak self] in
            let answer = await count()
            self?.take(answer, of: source)
        }
    }

    private func take(_ answer: Observed<RunningAgents>, of source: Int) {
        guard source == self.source else { return }
        last = (answer, now())
        question = nil
        if answer != given {
            onChange?()
        }
    }

    /// The last answer, unless it is too old to stand for now. The clock is the Mac's, which can be set back.
    private func standing(at moment: Date) -> Observed<RunningAgents>? {
        guard let last, abs(moment.timeIntervalSince(last.came)) <= Self.limit else { return nil }
        return last.answer
    }
}
