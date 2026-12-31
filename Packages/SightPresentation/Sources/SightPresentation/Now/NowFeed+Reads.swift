// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightUI

extension NowFeed: ActorsPage {
    func work(at moment: Date) -> (@Sendable () async -> NowWording.Read?)? {
        guard let wording, recording?.keepsRuns != false else { return nil }
        let given = given
        return { await wording.read(at: moment, given) }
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

    func gaveUp() {
        if let recording {
            told = Told(content: .unavailable(recording.line))
            say()
            return
        }
        if lastLook.budget.stopIfRunning() {
            let empty = NowActorList(heading: heading, rows: [], more: nil)
            told = Told(content: .listed(NowDay(actors: empty, lines: .tooMuch(at: now()))))
            if let source = wording?.source {
                lettingGo = Task {
                    await source.activity.letGoOfNewestLines()
                    await source.sinceLook.stored?.forget()
                }
            }
            say()
            return
        }
        NowLog.readDropped()
        told = Told(content: .unavailable(GlanceNotice.notRead.text.text))
        say()
    }
}
