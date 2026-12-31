// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Keeps a day as its source tells it, off the main actor, for one page or for several: the destinations list and the
/// activity timeline have one each (`LedgerKeeper` and `ActivityWording`, `SightPresentation`), the Now page has one
/// for its lines since the last look (`ActivitySinceLook`, there too), and every page that says who runs has the same
/// one (`ActorsKeeper`). Each makes something else of the same connections.
///
/// **Each thing once.** A day has far more connections than a minute, and one given twice would be two. So what was
/// made of the day is kept from read to read, the source is asked only for what came since, and what is kept and the
/// position it was told up to change together, with nothing in between that waits. What the source gives is applied
/// only when it goes on from exactly what is held then, or begins a book. So a read that was dropped, or passed by
/// another while it waited, leaves nothing half done: whatever it applied before it was dropped stays, and the next
/// read goes on from there.
///
/// **Another book** (`LedgerBook`) takes the place of the one held, whole: what was told before may have been erased or
/// may not hold any longer, so nothing of it stays, however many changes the new one has.
///
/// **The day can begin again** (`begin(_:)`): at an erase and at midnight the feed goes over to another day, and all
/// that was kept of the one before is let go of. Its days are numbered, so that a read or a page asked for before then,
/// whenever its turn comes, neither gives nor leaves anything of the day before.
public protocol DayKeeping: Actor {
    /// Where the day is read.
    var source: DaySource { get }

    /// Which of the feed's days is kept.
    var day: Int { get set }

    /// Where the day stands, or `nil` while none is held.
    var standing: DayStanding? { get set }

    /// Goes over to another book, of which nothing was told yet: everything kept of the one before goes.
    func open(_ book: LedgerBook)

    /// Whether something in this telling changes a sum already made, requiring the book from its start.
    func needsReplay(_ told: DayTelling) -> Bool

    /// Takes in what the book has gained.
    func apply(_ told: DayTelling)

    /// Lets go of everything kept of the day.
    func letGo()
}

public extension DayKeeping {
    func needsReplay(_: DayTelling) -> Bool {
        false
    }

    /// Goes over to one of the feed's days, letting go of all that is kept when it is a later one, and says whether it
    /// is the day kept now: one that is over is not gone back to.
    @discardableResult
    func begin(_ day: Int) -> Bool {
        if day > self.day {
            self.day = day
            standing = nil
            letGo()
        }
        return day == self.day
    }

    /// Asks the source until it has told the day as it stands at a moment, and says where it stands then, or `nil` when
    /// the read was told to stop, its day ended meanwhile, or the source gave what cannot be gone on from.
    ///
    /// `moved` is told of each part that has more after it, since the source has as long for the next as it had for
    /// that one. One that begins yet another book has not gone on, and is not told of: a source that only ever began
    /// again would otherwise never be given up.
    func catchUp(at moment: Date, moved: @Sendable () async -> Void = {}) async -> DayStanding? {
        let day = day
        let browserDay = source.browsers.edition.day
        var books = 0
        while !Task.isCancelled, browserDay == source.browsers.edition.day {
            let asked = standing?.position
            guard let told = try? await source.tell(from: asked, at: moment) else { return nil }
            // While it waited, the read may have been dropped, the day may have begun again, and another read may have
            // gone on from the same position.
            guard !Task.isCancelled, day == self.day, browserDay == source.browsers.edition.day,
                  standing?.position == asked else { return nil }
            let inputs = told.inputs
            guard inputs.follows == nil || inputs.follows == asked else {
                // Nothing can be made of what goes on from somewhere else. The day is asked for from its start, once:
                // with nothing held, an answer that goes on from anywhere is refused for good.
                guard asked != nil else { return nil }
                standing = nil
                continue
            }
            if inputs.follows != nil, needsReplay(told) {
                standing = nil
                continue
            }
            if inputs.follows == nil {
                books += 1
                open(inputs.position.book)
            }
            apply(told)
            let now = DayStanding(told, at: moment)
            standing = now
            guard inputs.hasMore else { return now }
            // A part with more after it that moves nothing on would be asked for for ever.
            guard inputs.position != asked else { return nil }
            if inputs.follows != nil || books == 1 {
                await moved()
            }
        }
        return nil
    }
}
