// SPDX-License-Identifier: Apache-2.0

// MARK: - Changes of the lists

extension LiveWiring {
    /// Glance begins to open. What waits is written first, for a second at the most, so that the first thing it shows
    /// is as new as what was seen; where nothing waits, or nothing is stored, the pages are told at once.
    func glanceOpens() async {
        await writeWhatWaits(atMost: Self.glanceLimit)
        await tellPages()
    }

    func woke() async {
        await checkDefaultBrowser()
    }

    /// One outstanding question to the system at most. A stop does not wait for its answer.
    func checkDefaultBrowser() async {
        guard let store = started.store, standing != .over, checking == nil else { return }
        let number = changes.known
        let question = Task { await parts.defaultBrowser() }
        checking = question
        let answer = await parts.value(of: question, until: nil)
        checking = nil
        if case let .some(.some(named)) = answer, standing != .over, number == changes.known,
           parts.differs(named, in: store)
        {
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
        _ = await parts.value(of: takeTurn(), until: parts.elapsed() + Self.listsLimit)
        return changes.isInForce(number)
    }

    /// Makes the changes that are known once the turns before this one are over. One try is enough for all of them.
    private func takeTurn() -> Task<Void, Never> {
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
        guard changes.isOwed, turnsUnderWay == 0, standing != .noLists else { return }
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
        guard changes.isOwed, edit == nil else { return }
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
        guard requested == changes.known else { return }
        guard let newest = found, standing != .over, edit == nil,
              newest.number == changes.known, let sampler = started.sampler
        else { return noteFailedTry() }
        let save = Task { await parts.save(newest.lists, in: store) }
        saving = save
        let result = await save.value
        saving = nil
        guard requested == changes.known else { return }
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
            let reading = Task { await changes.readingEnded(number, with: parts.readLists(in: store)) }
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
