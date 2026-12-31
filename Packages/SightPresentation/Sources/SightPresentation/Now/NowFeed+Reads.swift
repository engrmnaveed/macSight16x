// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightUI

extension NowFeed: ActorsPage {
    func work(at moment: Date) -> (@Sendable () async -> NowWording.Read?)? {
        guard let wording, recording?.keepsRuns != false else { return nil }
        let given = given(active ?? lastLook.budget)
        active = given.budget
        let browsers = wording.source.activity.browsers ?? wording.source.agents.browsers
        let answer = LookBudget.Answer(browsers)
        answered = answer
        given.budget.watch(self)
        return { [weak answer] in
            await wording.read(at: moment, given) { [weak answer] in answer }
        }
    }

    func work(again read: NowWording.Read, at moment: Date) -> (@Sendable () async -> NowWording.Read)? {
        guard let wording else { return nil }
        let given = given(read.budget)
        return { await wording.words(again: read, at: moment, given) }
    }

    private func given(_ budget: LookBudget) -> NowWording.Given {
        NowWording.Given(
            isOffline: isOffline, identities: identities, lastLook: budget.moment, budget: budget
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
        guard read.edition.isCurrent else { return }
        identities = read.identities
        say(read)
        if read.budget === lastLook.budget {
            lastLook.showed(connectionsReadThrough: read.shownThrough, at: read.moment)
        }
    }

    /// It is of a read that was shown already, so it is no look of its own.
    func wordedAgain(_ read: NowWording.Read) {
        guard read.edition.isCurrent else { return }
        say(read)
    }

    func replaceLines(for budget: LookBudget) {
        guard recording == nil, active === budget else { return }
        if let rows = answered?.rows, rows.budget === budget, rows.edition.isCurrent {
            reads.letGoOfDay()
            identities = rows.identities
            say(rows)
            return
        }
        guard told.validity?.isCurrent == true, told.budget === budget,
              case let .listed(day) = told.content, day.lines != nil else { return }
        reads.letGoOfDay()
        told.content = .listed(NowDay(actors: day.actors, lines: .tooMuch(at: now()), notice: day.notice))
        say()
    }

    func gaveUp() {
        defer { answered = nil }
        guard answered?.edition.isCurrent != false else { return }
        if let recording {
            told = Told(content: .unavailable(recording.line))
            say()
            return
        }
        if let rows = answered?.rows, rows.edition.isCurrent {
            rows.budget.stopIfRunning(atDeadline: true)
            identities = rows.identities
            say(rows)
            lettingGo = Task { [budget = rows.budget] in await budget.discardBooks() }
            return
        }
        NowLog.readDropped()
        told = Told(content: .unavailable(GlanceNotice.notRead.text.text))
        say()
    }
}
