// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

// MARK: - Changes of the lists

extension LiveWiring {
    /// Does the jobs that are due, unless they are under way already. While the store's time is not known none is
    /// begun: what is stored may still move, and must not have been deleted by its age before.
    func doJobs() async {
        guard standing != .over, deletion == nil, jobs == nil, let store = started.store else { return }
        let work = Task {
            if let time = parts.storeTime(of: store) {
                await parts.runJobs(in: store, at: time)
            }
            if !Task.isCancelled {
                await parts.retryCleanup(in: store)
            }
            recordChanged?()
        }
        jobs = work
        await work.value
        jobs = nil
    }

    func waitForDeletion() async {
        while let deletion {
            _ = await deletion.value
        }
    }

    func writeWhatWaits(atMost limit: Duration) async {
        guard deletion == nil, standing != .over, !changes.isOwed, let pipeline = started.pipeline else { return }
        _ = await parts.writeWhatWaits(pipeline, atMost: limit)
    }

    func changed() {
        recordChanged?()
        browsersChanged?()
        if pages.wantsStatus {
            pages.discardPending()
            Task { await tellPages() }
        }
    }

    /// Glance begins to open. What waits is written first, for a second at the most, so that the first thing it shows
    /// is as new as what was seen; where nothing waits, or nothing is stored, the pages are told at once.
    func glanceOpens() async {
        await writeWhatWaits(atMost: Self.glanceLimit)
        await tellPages()
    }

    func woke() async {
        await checkDefaultBrowser()
    }

    /// Count the system calls until they actually return, including those abandoned by a start or a list change.
    private func askDefault() async -> DefaultBrowser? {
        guard standing != .over else { return nil }
        guard questions < 3 else {
            retryWhenFree = true
            return nil
        }
        let end = parts.elapsed() + Self.listsLimit
        questions += 1
        let question = Task {
            let named = await parts.defaultBrowser()
            questions -= 1
            if retryWhenFree {
                retryWhenFree = false
                Task { await checkDefaultBrowser() }
            }
            return named
        }
        let answer = await parts.value(of: question, until: end)
        guard parts.elapsed() < end, let answer else {
            retryWhenFree = questions == 3
            return nil
        }
        return answer
    }

    func readLists(in store: Parts.Store, for number: Int) async -> Parts.Reading? {
        await waitForDeletion()
        guard standing != .over else { return nil }
        return await parts.readLists(in: store) { await self.answerForReading(number) }
    }

    private func answerForReading(_ number: Int) async -> DefaultBrowser? {
        await waitForDeletion()
        guard changes.known == number else { return nil }
        let named = await askDefault()
        guard standing != .over, changes.known == number else { return nil }
        guard let named else {
            missedDefault(atStart: started.pipeline == nil)
            return nil
        }
        changes.defaultUnknown = false
        return named
    }

    /// Invalidate even a completed reading waiting for its next turn. A start with no answer looks at nothing, so it
    /// holds nothing. The next silence after such a start still has to, though the default is not known already.
    private func missedDefault(atStart: Bool) {
        if !changes.defaultUnknown || (!atStart && !changes.isOwed) {
            changes.defaultUnknown = true
            if !atStart {
                _ = changes.oneMore()
                parts.holdWriting(in: started.store)
            }
            changed()
        }
        noteFailedTry()
    }

    /// Only a timely answer can replace the hold with an ordinary list change, even for the same browser.
    func checkDefaultBrowser() async {
        await waitForDeletion()
        guard let store = started.store, standing != .over, !checking else { return }
        checking = true
        let answer = await askDefault()
        checking = false
        guard standing != .over else { return }
        guard let answer else { return missedDefault(atStart: false) }
        if parts.differs(answer, in: store, refreshing: changes.defaultUnknown) {
            changes.defaultUnknown = false
            _ = await listsChanged()
        }
    }

    /// The browsers or the registry have changed: they are read again, and everything goes by them from then on.
    ///
    /// It says whether it does, after thirty seconds at the most. "No" means "not yet" for as long as anything looks:
    /// the change stays owed, and each minute tries it again. From this call until it is in force nothing of what
    /// connects is stored. Only a confirmed clearing can end that hold.
    func listsChanged() async -> Bool {
        guard standing != .over else { return false }
        let number = changes.oneMore()
        parts.holdWriting(in: started.store)
        changed()
        guard deletion == nil else { return false }
        _ = await parts.value(of: takeTurn(), until: parts.elapsed() + Self.listsLimit)
        return changes.isInForce(number)
    }

    /// Makes the changes that are known once the turns before this one are over. One try is enough for all of them.
    func takeTurn() -> Task<Void, Never> {
        let before = latestTurn
        let number = changes.known
        turnsUnderWay += 1
        let turn = Task {
            await before?.value
            if !changes.wasTried(number) {
                await makeChanges()
            }
            turnsUnderWay -= 1
        }
        latestTurn = turn
        return turn
    }

    /// Tries again to make the changes that are not in force, unless that is under way. A start that has no lists yet
    /// tries again by itself.
    func makeOwedChanges() async {
        guard deletion == nil, changes.isOwed, !changes.defaultUnknown, turnsUnderWay == 0,
              standing != .noLists else { return }
        changes.tryAgain()
        // Without a limit of its own, and no longer than the minute lasts: a stop ends that, and waits for it.
        _ = await parts.value(of: takeTurn(), until: nil)
    }

    /// One try. The pipeline has the lists before the pages are read by them, and the pages are told twice: at once,
    /// since what is read by the new lists leaves the browser out already, and when the store has cleared it.
    private func makeChanges() async {
        // A start reads the lists early, and they can change until it has made the pipeline. One that goes on with it
        // can have begun while the last one was waited for.
        var seen: Task<Void, Never>?
        while let steps, steps != seen {
            seen = steps
            await steps.value
        }
        guard deletion == nil, changes.isOwed, !changes.defaultUnknown, edit == nil else { return }
        guard standing != .noLists else {
            // The start goes on with them now, and not with the next minute.
            await lookAgain()
            Task { await openRuns() }
            return
        }
        // Without a pipeline nothing looks, and there is nothing to change.
        guard let pipeline = started.pipeline, let sessions = started.sessions, let store = started.store,
              standing != .over
        else { return }
        let requested = changes.known
        let found = await listsForChange(in: store)
        await waitForDeletion()
        guard requested == changes.known else { return }
        changes.unreadable = found == nil
        browsersChanged?()
        guard let newest = found, standing != .over, edit == nil,
              newest.number == changes.known, let sampler = started.sampler
        else { return noteFailedTry() }
        applying = true
        defer { applying = false }
        let save = Task { await parts.save(newest.lists, in: store) }
        saving = save
        let result = await save.value
        saving = nil
        guard requested == changes.known else { return }
        changes.unreadable = result == nil
        browsersChanged?()
        guard let lists = result, standing != .over, edit == nil,
              await parts.change(pipeline, sessions, to: lists)
        else { return noteFailedTry() }
        await install(lists, number: newest.number, over: sampler, on: pipeline)
        // Pages that do not come back hold up no change that comes after this one.
        Task {
            await tellPages()
            await writeWhatWaits(atMost: Self.openingLimit)
            await tellPages()
        }
    }

    /// Reads the lists for a change, for thirty seconds at the most. A reading that takes longer goes on, and what it
    /// gives is used by the next try, where no other change has come to be known since it began.
    private func listsForChange(in store: Parts.Store) async -> LiveChanges<Parts.Reading>.Numbered? {
        if let number = changes.beginReading() {
            let reading = Task { await changes.readingEnded(number, with: readLists(in: store, for: number)) }
            _ = await parts.value(of: reading, until: parts.elapsed() + Self.listsLimit)
        }
        return changes.takeLists()
    }

    func install(_ lists: Parts.Lists, number: Int, over sampler: Parts.Sampler, on pipeline: Parts.Pipeline) async {
        guard standing != .over else { return }
        await parts.readDays(by: lists, over: sampler)
        guard standing != .over, edit == nil else { return }
        if number == changes.known, changes.isOwed {
            guard await parts.goOnWriting(pipeline, by: lists) else { return noteFailedTry() }
        }
        changes.areInForce(upTo: number)
        changes.unreadable = false
        browsersChanged?()
        await noteOwnList()
    }

    /// A try to make the changes came to nothing. The pages are told as soon as there is something else to say.
    private func noteFailedTry() {
        guard standing != .over, edit == nil else { return }
        parts.failedAttempt(in: started.store)
        let hold = changes.hold
        changes.tryFailed()
        if changes.hold != hold || pages.wantsStatus {
            Task { await tellPages() }
        }
    }
}
