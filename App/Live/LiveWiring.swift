// SPDX-License-Identifier: Apache-2.0

/// The one owner of what records on this Mac: it takes the steps of a start one after another, each only once the one
/// before it is done (docs/engineering/architecture.md §17).
///
/// The meter, Glance and the windows do not wait for it, and demo mode never makes one. It serves one run of the app:
/// it starts once, and a start that ended early is not tried again.
actor LiveWiring<Parts: LiveParts> {
    /// How long a start waits for the pipeline to open its runs. The clearing before that can take minutes, and does
    /// not end while the disk is full. The vitals wait with it, and their sampler holds an hour.
    static var openingLimit: Duration {
        .seconds(600)
    }

    /// How long the pages wait each minute for what the pipeline still has to write. The store can be busy for minutes,
    /// and they are told all the same.
    static var writingLimit: Duration {
        .seconds(5)
    }

    /// The same where Glance opens and the person looks at it.
    static var glanceLimit: Duration {
        .seconds(1)
    }

    private let parts: Parts
    private let pages: LivePages

    /// How the start stands.
    private(set) var standing = LiveStanding.notStarted

    /// What was started, each kept from the moment it is there. Nothing else holds the place, so it is given back when
    /// this value goes, or when the copy ends in whatever way. A second copy keeps its own too, or the one that records
    /// could not tell that another is open.
    private(set) var started = Started()

    /// The steps of the start, while they are taken.
    private var steps: Task<LiveStanding, Never>?

    /// The loop of the minutes, once it was begun.
    private var minutes: Task<Void, Never>?
    /// Whether the pipeline is being asked to write what waits, and whether the jobs are under way: neither is begun a
    /// second time meanwhile, or calls that do not come back would add up, one more each minute.
    private var isWriting = false
    private var isAtJobs = false

    /// The latest change of the lists: the next one waits for it.
    private var latestChange: Task<Bool, Never>?

    /// The one taking down, which says how it went.
    private var ending: Task<LiveStopped, Never>?

    /// What a start has come to have, in the order of its steps.
    struct Started {
        var place: Parts.Place?
        var store: Parts.Store?
        var sampler: Parts.Sampler?
        var sessions: Parts.Sessions?
        var pipeline: Parts.Pipeline?
    }

    /// Makes the wiring. It asks the parts for nothing until `start()`, and tells the pages nothing.
    init(parts: Parts, pages: LivePages) {
        self.parts = parts
        self.pages = pages
    }

    // MARK: - The start

    /// Starts everything that records, and comes back once the pipeline has opened its runs, or the start has ended
    /// early or was stopped. Asked for a second time it does nothing.
    func start() async {
        guard standing == .notStarted else { return }
        standing = .starting
        // Before anything that can take time: the minutes that the database may need are not looked at, and the store
        // is told so.
        let appStarted = parts.elapsed()
        let steps = Task { await takeSteps(appStarted: appStarted) }
        self.steps = steps
        await stand(steps.value)
        if standing == .opening, let pipeline = started.pipeline {
            let isOpen = await parts.waitUntilOpen(pipeline, atMost: Self.openingLimit)
            stand(isOpen ? .recording : .pipelineNotOpen)
            // What the last start left is closed now, and a page may have been open all the while.
            await tellPages()
        }
        beginMinutes()
    }

    /// Notes how the start stands, unless it was stopped meanwhile.
    private func stand(_ next: LiveStanding) {
        guard standing != .over else { return }
        standing = next
    }

    /// Takes the steps up to the pipeline, and says how the start stands then. Once it is stopped it takes no more.
    private func takeSteps(appStarted: Duration) async -> LiveStanding {
        do {
            // First of all. A copy that is not the first may not even open the database: its opening alone can change
            // the file under the copy that records.
            let place = try await parts.takePlace()
            started.place = place
            guard standing != .over else { return .over }
            guard place.mayRecord else { return .secondCopy }
            let lists = await parts.readLists()
            guard standing != .over else { return .over }
            // Also without the lists: the vitals are stored in the same database.
            let store = try await parts.openStore(in: place)
            started.store = store
            guard standing != .over else { return .over }
            // Without a list nobody can tell a browser, and where a browser connects is never stored.
            guard let lists else { return .noLists }
            let time = try await parts.startFlowTime(of: store, appStarted: appStarted)
            guard standing != .over else { return .over }
            return await startLooking(lists, in: store, by: time)
        } catch {
            return .storeNotOpen
        }
    }

    /// The steps from the first look on. None of them can fail: what each cannot do it says itself.
    private func startLooking(
        _ lists: Parts.Lists, in store: Parts.Store, by time: Parts.FlowTime
    ) async -> LiveStanding {
        let sampler = await parts.startSampler(after: time)
        started.sampler = sampler
        guard standing != .over else { return .over }
        let sessions = await parts.startSessions(lists, over: sampler)
        started.sessions = sessions
        guard standing != .over else { return .over }
        started.pipeline = await parts.startPipeline(
            PipelineParts(lists: lists, store: store, time: time, sampler: sampler, sessions: sessions)
        )
        guard standing != .over else { return .over }
        await parts.readDays(by: lists)
        return .opening
    }

    // MARK: - The minute

    /// Begins the loop of the minutes, where there is a database to store the vitals in. Not before the pipeline has
    /// opened its runs, or had its time for it: a pull can move the store's time by a correction of the clock, and an
    /// earlier start's runs that are still open would then get too late an end.
    private func beginMinutes() {
        guard standing != .over, minutes == nil, let store = started.store else { return }
        minutes = Task(priority: .utility) { [weak self, parts] in
            await parts.pullEachMinute(into: store) { [weak self] in await self?.pullEnded() }
        }
    }

    /// What is done each minute once the pull is over, whatever came of it: what waits is written, so that the pages
    /// read it; they are told; and the jobs run, which nobody waits for.
    private func pullEnded() async {
        if !isWriting {
            isWriting = true
            await noticeLateOpening()
            await writeWhatWaits(atMost: Self.writingLimit)
            isWriting = false
        }
        await tellPages()
        await doJobs()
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

    // MARK: - The stop

    /// Stops everything that was started, for good, and comes back when it has ended or when the limit of `why` is
    /// over, whichever comes first. A start under way takes no further step.
    ///
    /// Everything is taken down once, for whoever asks first. Who asks later waits for the same, each for as long as
    /// its own reason allows: a quit while Sight is being removed is not held longer than another quit.
    func stop(_ why: LiveStop) async -> LiveStopped {
        standing = .over
        let ending = ending ?? Task { await takeDown(why) }
        self.ending = ending
        let limit = parts.elapsed() + why.limit
        // Whichever comes first says so. What takes down cannot be cancelled, and is not waited for after the limit.
        let (answers, answer) = AsyncStream<LiveStopped>.makeStream()
        Task {
            await answer.yield(ending.value)
        }
        let limited = Task { [parts] in
            guard await (try? parts.sleep(until: limit)) != nil else { return }
            answer.yield(.outOfTime)
        }
        defer { limited.cancel() }
        for await stopped in answers {
            return stopped
        }
        return .outOfTime
    }

    /// Ends what was started, the last first, and says how it went.
    private func takeDown(_ why: LiveStop) async -> LiveStopped {
        // First of all: no pull and no job begins any more, and one that is under way gives up the step it is in, which
        // the pipeline's last writes would wait for. It is waited for only before the database is closed under it.
        minutes?.cancel()
        // What the step under way gives has to be taken down too.
        _ = await steps?.value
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
        var isClosed = true
        if let store = started.store {
            isClosed = await parts.closeStore(store)
        }
        // Last of all, and only once the database is closed: from then on another copy may open it.
        started = Started(place: why.keepsPlace || !isClosed ? started.place : nil)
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

    /// The browsers or the registry have changed: they are read again, and everything goes by them from then on. It
    /// says whether it does. Where they make no pair that can be used, or nothing looks, all stays as it was.
    ///
    /// Changes are made one at a time, and each reads the lists as they are when its turn comes, so the last one asked
    /// for is the one that stays. It does not wait for the clearing of where a new browser connected.
    func listsChanged() async -> Bool {
        let before = latestChange
        let turn = Task {
            _ = await before?.value
            return await useListsAsTheyAre()
        }
        latestChange = turn
        return await turn.value
    }

    /// One change. The pipeline has the lists before the pages are read by them, and the pages are told twice: at once,
    /// since what is read by the new lists leaves the browser out already, and when the store has cleared it.
    private func useListsAsTheyAre() async -> Bool {
        // A start reads the lists early, and they can change until it has made the pipeline.
        _ = await steps?.value
        guard standing != .over, let pipeline = started.pipeline, let sessions = started.sessions,
              let lists = await parts.readLists(),
              standing != .over, await parts.change(pipeline, sessions, to: lists)
        else { return false }
        guard standing != .over else { return true }
        await parts.readDays(by: lists)
        await tellPages()
        Task {
            await writeWhatWaits(atMost: Self.openingLimit)
            await tellPages()
        }
        return true
    }

    /// Has the pipeline write what waits, if there is one.
    private func writeWhatWaits(atMost limit: Duration) async {
        guard standing != .over, let pipeline = started.pipeline else { return }
        _ = await parts.writeWhatWaits(pipeline, atMost: limit)
    }

    /// Tells the pages that the day may have new data, unless everything is being taken down.
    private func tellPages() async {
        guard standing != .over else { return }
        await pages.dayHasNewData()
    }
}
