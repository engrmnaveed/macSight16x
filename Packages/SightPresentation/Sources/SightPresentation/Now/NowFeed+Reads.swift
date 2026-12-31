// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightUI
import Synchronization

extension NowFeed: ActorsPage {
    /// Only this request can supply the rows if the extra read is still waiting at the deadline.
    final class Answer: Sendable {
        let day = Mutex<AgentsReading?>(nil)
    }

    func work(at moment: Date) -> (@Sendable () async -> NowWording.Read?)? {
        guard let wording, recording?.keepsRuns != false else { return nil }
        let given = given
        let answer = Answer()
        answered = answer
        if given.lastLook != nil {
            given.budget.watch(self)
        }
        return { [weak answer] in
            await wording.read(at: moment, given) { [weak answer] day in
                answer?.day.withLock { $0 = day }
            }
        }
    }

    func work(again read: NowWording.Read, at moment: Date) -> (@Sendable () async -> NowWording.Read)? {
        guard let wording else { return nil }
        let given = given
        return { await wording.words(again: read, at: moment, given) }
    }

    private var given: NowWording.Given {
        NowWording.Given(
            isOffline: isOffline, identities: identities, lastLook: lastLook.moment, budget: lastLook.budget
        )
    }

    func load() {
        guard wording != nil || recording != nil else {
            if source == nil {
                told = Told(content: Self.notVisible)
                say()
            }
            return
        }
        told = Told(content: .loading(heading))
        say()
    }

    /// The numbers of the rows are kept for the next read, and the person has seen as far as this one goes.
    func finished(_ read: NowWording.Read) {
        answered = nil
        guard read.activity?.validity?.isCurrent != false else {
            reads.dayBeganAgain()
            return
        }
        identities = read.identities
        say(read)
        lastLook.showed(connectionsReadThrough: read.shownThrough, at: read.moment)
    }

    /// It is of a read that was shown already, so it is no look of its own.
    func wordedAgain(_ read: NowWording.Read) {
        guard read.activity?.validity?.isCurrent != false else {
            reads.dayBeganAgain()
            return
        }
        say(read)
    }

    func replaceLines(for budget: LookBudget) {
        guard lastLook.budget === budget, case let .listed(day) = told.content, day.lines != nil else { return }
        reads.letGoOfDay()
        told.content = .listed(NowDay(actors: day.actors, lines: .tooMuch(at: now()), notice: day.notice))
        say()
    }

    func gaveUp() {
        defer { answered = nil }
        if let recording {
            told = Told(content: .unavailable(recording.line))
            say()
            return
        }
        if let day = answered?.day.withLock({ $0 }), let wording, lastLook.budget.stopIfRunning() {
            let moment = now()
            var activity = NowActivity(
                lines: .tooMuch(at: moment), newestNotable: nil, looking: nil,
                connectionsReadThrough: .unknown(.notReported), worded: 0
            )
            activity.browsers = wording.source.activity.wording?.source.browsers.ids ?? []
            say(wording.words(of: day, activity, at: moment, given))
            lettingGo = Task { [budget = lastLook.budget] in await budget.discardBooks() }
            return
        }
        NowLog.readDropped()
        told = Told(content: .unavailable(GlanceNotice.notRead.text.text))
        say()
    }
}
