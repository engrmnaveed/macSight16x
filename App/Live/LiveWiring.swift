// SPDX-License-Identifier: Apache-2.0

/// The one owner of what records on this Mac: it takes the steps of a start one after another, each only once the one
/// before it is done (docs/engineering/architecture.md §17).
///
/// The meter, Glance and the windows do not wait for it, and demo mode never makes one. It serves one run of the app:
/// it starts once, and a start that ended early is not tried again, but for the lists of agents and browsers. The
/// vitals are stored without them, what looks waits for them, and each minute tries again.
actor LiveWiring<Parts: LiveParts> {
    private let parts: Parts
    private let pages: LiveTelling

    /// How the start stands.
    private(set) var standing = LiveStanding.notStarted

    /// What was started, each kept from the moment it is there. Nothing else holds the place, so it is given back when
    /// this value goes, or when the copy ends in whatever way. A second copy keeps its own too, or the one that records
    /// could not tell that another is open.
    private(set) var started = LiveStarted<Parts>()

    /// When the start was asked for, on the clock of the parts.
    private var appStarted = Duration.zero
    /// The steps of the start, or of the latest try to go on with it, which has noted how it stands once this ends.
    private var steps: Task<Void, Never>?
    /// The wait for the lists. A stop ends it: what the reading still gives has not to be ended.
    private var waitForLists: Task<Parts.Lists?, Never>?

    /// The loop of the minutes, once it was begun.
    private var minutes: Task<Void, Never>?
    /// What is under way, of what may be asked for again meanwhile: it is not begun a second time, or calls that do not
    /// come back would add up, one more each minute.
    private var isLookingAgain = false
    private var isOpeningRuns = false
    private var isWriting = false
    private var isAtJobs = false
    /// The pages are being told, and whether they are to be told once more after that.
    private var telling: Task<Void, Never>?
    private var isTellingOwed = false

    /// The changes of the lists that are known, and which of them are in force.
    private var changes = LiveChanges<Parts.Lists>()
    /// The latest turn in which changes are made, which the next one waits for, and how many have not ended.
    private var latestTurn: Task<Void, Never>?
    private(set) var turnsUnderWay = 0

    /// The one taking down, which says how it went.
    private var ending: Task<LiveStopped, Never>?

    /// Makes the wiring. It asks the parts for nothing until `start()`, and tells the pages nothing.
    init(parts: Parts, pages: LivePages) {
        self.parts = parts
        self.pages = LiveTelling(pages)
    }

    // MARK: - The start

    /// Starts everything that records, and comes back once the pipeline has opened its runs, or the start has ended
    /// early or was stopped. Asked for a second time it does nothing.
    func start() async {
        guard standing == .notStarted else { return }
        standing = .starting
        // Before anything that can take time: the minutes that the database may need are not looked at, and the store
        // is told so.
        appStarted = parts.elapsed()
        let first = Task { await stand(openAndLook()) }
        steps = first
        await first.value
        await openRuns()
        beginMinutes()
    }

    /// Notes how the start stands, unless it was stopped meanwhile.
    private func stand(_ next: LiveStanding) {
        guard standing != .over else { return }
        standing = next
    }

    /// Takes the steps up to the pipeline, and says how the start stands then. Once it is stopped it takes no more.
    private func openAndLook() async -> LiveStanding {
        do {
            // First of all. A copy that is not the first may not even open the database: its opening alone can change
            // the file under the copy that records.
            let place = try await parts.takePlace()
            started.place = place
            guard standing != .over else { return .over }
            guard place.mayRecord else { return .secondCopy }
            // Whatever becomes of the lists: the vitals are stored in it.
            let store = try await parts.openStore(in: place)
            started.store = store
            return await look(in: store, listsWithin: Self.listsLimit)
        } catch {
            return .storeNotOpen
        }
    }

    /// The steps from the lists on. Without a list nobody can tell a browser, and where a browser connects is never
    /// stored, so nothing looks before they are there.
    private func look(in store: Parts.Store, listsWithin limit: Duration?) async -> LiveStanding {
        guard let newest = await lists(in: store, within: limit) else { return .noLists }
        let lists = newest.lists
        guard standing != .over else { return .over }
        guard let time = try? await parts.startFlowTime(of: store, appStarted: appStarted) else { return .storeNotOpen }
        guard standing != .over else { return .over }
        // From here on none of the steps can fail: what each cannot do it says itself.
        let sampler = await parts.startSampler(after: time)
        started.sampler = sampler
        guard standing != .over else { return .over }
        let sessions = await parts.startSessions(lists, over: sampler)
        started.sessions = sessions
        guard standing != .over else { return .over }
        started.pipeline = await parts.startPipeline(
            PipelineParts(lists: lists, store: store, time: time, sampler: sampler, sessions: sessions)
        )
        areInForce(upTo: newest.number)
        guard standing != .over else { return .over }
        await parts.readDays(by: lists)
        return .opening
    }

    /// Reads the lists for a start, or gives `nil` where they make no pair, or have not come within a limit. What a
    /// reading gives after that is not used: they can have changed since it began. Where a change came to be known
    /// while they were read they are read again, so nothing begins to look by lists that are known to be old.
    private func lists(in store: Parts.Store, within limit: Duration?) async -> LiveChanges<Parts.Lists>.Numbered? {
        let moment = limit.map { parts.elapsed() + $0 }
        while standing != .over {
            let number = changes.known
            let reading = Task { await parts.readLists(in: store) }
            let wait = Task { await parts.value(of: reading, until: moment).flatMap(\.self) }
            waitForLists = wait
            guard let lists = await wait.value else { return nil }
            if number == changes.known {
                return LiveChanges.Numbered(lists: lists, number: number)
            }
        }
        return nil
    }

    /// Goes on with a start that has waited for the lists, if they are there now. It gives them all the time that they
    /// take, since nothing waits for it: where they always need longer than a start can wait, they come all the same.
    /// No other try is begun beside it.
    private func lookAgain() async {
        guard standing == .noLists, !isLookingAgain, let store = started.store else { return }
        isLookingAgain = true
        let again = Task {
            await stand(look(in: store, listsWithin: nil))
            isLookingAgain = false
        }
        steps = again
        await again.value
    }

    /// Waits for the pipeline to open its runs, where a start has come that far, and tells the pages.
    private func openRuns() async {
        guard standing == .opening, !isOpeningRuns, let pipeline = started.pipeline else { return }
        isOpeningRuns = true
        let isOpen = await parts.waitUntilOpen(pipeline, atMost: Self.openingLimit)
        isOpeningRuns = false
        stand(isOpen ? .recording : .pipelineNotOpen)
        // What the last start left is closed now, and a page may have been open all the while.
        await tellPages()
    }
}

// MARK: - The minute

extension LiveWiring {
    /// Begins the loop of the minutes, where there is a database to store the vitals in. Where a pipeline was started,
    /// not before it has opened its runs or had its time for it: a pull follows no correction of the clock while an
    /// earlier start's runs have no end, and the pipeline ends them first (store.md §7).
    private func beginMinutes() {
        guard standing != .over, minutes == nil, let store = started.store else { return }
        minutes = Task(priority: .utility) { [weak self, parts] in
            await parts.pullEachMinute(into: store) { [weak self] in await self?.pullEnded() }
        }
    }

    /// What is done each minute once the pull is over, whatever came of it: what waits is written, so that the pages
    /// read it; they are told; and the jobs run, which nobody waits for. A start that waits for the lists comes last,
    /// and so does a change of them that is not in force: either can take minutes.
    private func pullEnded() async {
        if !isWriting {
            isWriting = true
            await noticeLateOpening()
            await writeWhatWaits(atMost: Self.writingLimit)
            isWriting = false
        }
        await tellPages()
        await doJobs()
        await lookAgain()
        await makeOwedChanges()
        await openRuns()
    }

    /// A pipeline that was not open in time goes on trying, and may be by now.
    private func noticeLateOpening() async {
        guard standing == .pipelineNotOpen, let pipeline = started.pipeline else { return }
        if await parts.waitUntilOpen(pipeline, atMost: Self.writingLimit) {
            stand(.recording)
        }
    }

    /// Does the jobs that are due, unless they are under way already. While the store's time is not known none is
    /// begun: what is stored may still move, and must not have been deleted by its age before.
    private func doJobs() async {
        guard standing != .over, !isAtJobs,
              let store = started.store, let time = parts.storeTime(of: store)
        else { return }
        isAtJobs = true
        await parts.runJobs(in: store, at: time)
        isAtJobs = false
    }
}

// MARK: - The stop

extension LiveWiring {
    /// Stops everything that was started, for good, and comes back when it has ended or when the limit of `why` is
    /// over, whichever comes first. A start under way takes no further step.
    ///
    /// Everything is taken down once, for whoever asks first. Who asks later waits for the same, each for as long as
    /// its own reason allows: a quit while Sight is being removed is not held longer than another quit.
    func stop(_ why: LiveStop) async -> LiveStopped {
        standing = .over
        pages.close()
        let ending = ending ?? Task { await takeDown(why) }
        self.ending = ending
        // What takes down cannot be cancelled, and is not waited for after the limit.
        return await parts.value(of: ending, until: parts.elapsed() + why.limit) ?? .outOfTime
    }

    /// Ends what was started, the last first, and says how it went.
    private func takeDown(_ why: LiveStop) async -> LiveStopped {
        // First of all: no pull and no job begins any more, and one that is under way gives up the step it is in, which
        // the pipeline's last writes would wait for. It is waited for only before the database is closed under it.
        minutes?.cancel()
        waitForLists?.cancel()
        // What the step under way gives has to be taken down too.
        await steps?.value
        var isRebuildOwed: Bool?
        if let pipeline = started.pipeline {
            // While the sampler still looks. A run that was last read more than a few seconds before its end would
            // be stored with a gap at its end, in which Sight was looking all the while.
            isRebuildOwed = await parts.stopPipeline(pipeline, rebuilding: why.rebuilds)
        }
        if let sessions = started.sessions {
            await parts.stopSessions(sessions)
        }
        if let sampler = started.sampler {
            await parts.stopSampler(sampler)
        }
        await minutes?.value
        // Only pages that were being called as the stop came: nothing else is told any more.
        await telling?.value
        var isClosed = true
        if let store = started.store {
            isClosed = await parts.closeStore(store)
        }
        // Last of all, and only once the database is closed: from then on another copy may open it.
        started = LiveStarted(place: why.keepsPlace || !isClosed ? started.place : nil)
        return isClosed ? .ended(isRebuildOwed: isRebuildOwed) : .databaseStaysOpen
    }
}

// MARK: - The pages

extension LiveWiring {
    /// Glance begins to open. What waits is written first, for a second at the most, so that the first thing it shows
    /// is as new as what was seen; where nothing waits, or nothing is stored, the pages are told at once.
    func glanceOpens() async {
        await writeWhatWaits(atMost: Self.glanceLimit)
        await tellPages()
    }

    /// The browsers or the registry have changed: they are read again, and everything goes by them from then on.
    ///
    /// It says whether it does, after thirty seconds at the most. "No" means "not yet" for as long as anything looks:
    /// the change stays owed, and each minute tries it again. From this call until it is in force nothing of what
    /// connects is stored, however long that takes, so it is called as soon as a change is known. It does not wait for
    /// the clearing of where a new browser connected.
    func listsChanged() async -> Bool {
        guard standing != .over else { return false }
        let number = changes.oneMore()
        parts.holdWriting()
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
    private func makeOwedChanges() async {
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
        guard changes.isOwed else { return }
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
        guard let newest = await listsForChange(in: store), standing != .over,
              await parts.change(pipeline, sessions, to: newest.lists)
        else { return noteFailedTry() }
        areInForce(upTo: newest.number)
        guard standing != .over else { return }
        await parts.readDays(by: newest.lists)
        // Pages that do not come back hold up no change that comes after this one.
        Task {
            await tellPages()
            await writeWhatWaits(atMost: Self.openingLimit)
            await tellPages()
        }
    }

    /// Reads the lists for a change, for thirty seconds at the most. A reading that takes longer goes on, and what it
    /// gives is used by the next try, where no other change has come to be known since it began.
    private func listsForChange(in store: Parts.Store) async -> LiveChanges<Parts.Lists>.Numbered? {
        if let number = changes.beginReading() {
            let reading = Task { await changes.readingEnded(number, with: parts.readLists(in: store)) }
            _ = await parts.value(of: reading, until: parts.elapsed() + Self.listsLimit)
        }
        return changes.takeLists()
    }

    /// The pipeline goes by lists as new as this change. Once they are as new as the latest one, what waits is written.
    private func areInForce(upTo number: Int) {
        let wasOwed = changes.isOwed
        changes.areInForce(upTo: number)
        if wasOwed, !changes.isOwed, standing != .over {
            parts.goOnWriting()
        }
    }

    /// A try to make the changes came to nothing. The pages are told as soon as there is something else to say.
    private func noteFailedTry() {
        let hold = changes.hold
        changes.tryFailed()
        if changes.hold != hold {
            Task { await tellPages() }
        }
    }

    /// Has the pipeline write what waits, if there is one and it may write.
    private func writeWhatWaits(atMost limit: Duration) async {
        guard standing != .over, !changes.isOwed, let pipeline = started.pipeline else { return }
        _ = await parts.writeWhatWaits(pipeline, atMost: limit)
    }

    /// Tells the pages that the day may have new data, unless everything is being taken down. Whoever asks while they
    /// are being told waits for nothing: they are told once more after that, however many have asked, so pages that do
    /// not come back have one call and not one more each minute.
    private func tellPages() async {
        guard standing != .over else { return }
        isTellingOwed = true
        guard telling == nil else { return }
        let telling = Task {
            while isTellingOwed, standing != .over {
                isTellingOwed = false
                await pages.tell(changes.hold)
            }
            self.telling = nil
        }
        self.telling = telling
        await telling.value
    }
}
