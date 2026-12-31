// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightExplain
import SightStore

/// The one owner of what records on this Mac: it takes the steps of a start one after another, each only once the one
/// before it is done (docs/engineering/architecture.md §17).
///
/// The meter, Glance and the windows do not wait for it, and demo mode never makes one. It serves one run of the app:
/// it starts once, and a start that ended early is not tried again, but for the lists of agents and browsers. The
/// vitals are stored without them, what looks waits for them, and each minute tries again.
actor LiveWiring<Parts: LiveParts> {
    let parts: Parts
    let pages: LiveTelling
    nonisolated let browserSessions = BrowserSessions()
    var deletion: Task<EraseFailure?, Never>?
    var assembling = false
    var applying = false
    var recordChanged: (@Sendable () -> Void)?
    var browsersChanged: (@Sendable () -> Void)?

    /// How the start stands.
    private(set) var standing = LiveStanding.notStarted

    /// What was started, each kept from the moment it is there. Nothing else holds the place, so it is given back when
    /// this value goes, or when the copy ends in whatever way. A second copy keeps its own too, or the one that records
    /// could not tell that another is open.
    private(set) var started = LiveStarted<Parts>()

    /// When the start was asked for, on the clock of the parts.
    private var appStarted = Duration.zero
    /// The steps of the start, or of the latest try to go on with it, which has noted how it stands once this ends.
    private(set) var steps: Task<Void, Never>?
    /// The wait for the lists. A stop ends it: what the reading still gives has not to be ended.
    private var waitForLists: Task<Parts.Reading?, Never>?
    var saving: Task<Parts.Lists?, Never>?
    var noting: Task<Void, Never>?
    var checking = false
    var questions = 0
    var retryWhenFree = false
    var edit: Task<Bool, Never>?
    private var failure: StoreError?
    private var failedToClose = false

    /// The loop of the minutes, once it was begun.
    private var minutes: Task<Void, Never>?
    /// What is under way, of what may be asked for again meanwhile: it is not begun a second time, or calls that do not
    /// come back would add up, one more each minute.
    private var isLookingAgain = false
    private var isOpeningRuns = false
    private var isWriting = false
    var jobs: Task<Void, Never>?
    private(set) var firstMinuteEnded = false
    /// The pages are being told, and whether they are to be told once more after that.
    private var telling: Task<Void, Never>?
    private var isTellingOwed = false

    /// The changes of the lists that are known, and which of them are in force.
    var changes = LiveChanges<Parts.Reading>()
    /// The latest turn in which changes are made, which the next one waits for, and how many have not ended.
    var latestTurn: Task<Void, Never>?
    var turnsUnderWay = 0

    /// The one taking down, which says how it went.
    private var ending: Task<LiveStopped, Never>?
    private var removalRefused = false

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
        changed()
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
        changed()
    }

    /// Takes the steps up to the pipeline, and says how the start stands then. Once it is stopped it takes no more.
    private func openAndLook() async -> LiveStanding {
        do {
            // First of all. A copy that is not the first may not even open the database: its opening alone can change
            // the file under the copy that records.
            let place = try await parts.takePlace()
            started.place = place
            guard standing != .over else { return .over }
            guard place.mayRecord else {
                parts.unavailable()
                return .secondCopy
            }
            // Whatever becomes of the lists: the vitals are stored in it.
            let store = try await parts.openStore(in: place)
            started.store = store
            recordChanged?()
            if changes.isOwed {
                parts.holdWriting(in: store)
            }
            return await look(in: store, listsWithin: Self.listsLimit)
        } catch {
            parts.unavailable()
            failedToClose = error is LiveCloseFailure
            failure = failedToClose ? .writeFailed : error as? StoreError ?? .cannotOpen
            return .storeNotOpen
        }
    }

    /// The steps from the lists on. Without a list nobody can tell a browser, and where a browser connects is never
    /// stored, so nothing looks before they are there.
    private func look(in store: Parts.Store, listsWithin limit: Duration?) async -> LiveStanding {
        defer { assembling = false }
        guard let newest = await lists(in: store, within: limit) else { return .noLists }
        let lists = newest.lists
        guard standing != .over else { return .over }
        let time: Parts.FlowTime
        do {
            time = try await parts.startFlowTime(of: store, appStarted: appStarted)
        } catch {
            failure = error as? StoreError ?? .writeFailed
            return .storeNotOpen
        }
        guard standing != .over else { return .over }
        // From here on none of the steps can fail: what each cannot do it says itself.
        let sampler = await parts.startSampler(after: time)
        started.sampler = sampler
        guard standing != .over else { return .over }
        let sessions = await parts.startSessions(lists, over: sampler)
        started.sessions = sessions
        guard standing != .over else { return .over }
        let pipeline = await parts.startPipeline(
            PipelineParts(lists: lists, store: store, time: time, sampler: sampler, sessions: sessions)
        ) { [weak self] in Task { await self?.tellPages() } }
        started.pipeline = pipeline
        await install(lists, number: newest.number, over: sampler, on: pipeline)
        return .opening
    }

    /// Reads the lists for a start, or gives `nil` where they make no pair, or have not come within a limit. What a
    /// reading gives after that is not used: they can have changed since it began. Where a change came to be known
    /// while they were read they are read again, so nothing begins to look by lists that are known to be old.
    private func lists(in store: Parts.Store, within limit: Duration?) async -> LiveChanges<Parts.Lists>.Numbered? {
        let moment = limit.map { parts.elapsed() + $0 }
        while standing != .over {
            assembling = false
            await waitForDeletion()
            guard standing != .over else { return nil }
            let number = changes.known
            let reading = Task { await readLists(in: store, for: number) }
            let wait = Task { await parts.value(of: reading, until: moment).flatMap(\.self) }
            waitForLists = wait
            let found = await wait.value
            await waitForDeletion()
            guard number == changes.known else { continue }
            guard standing != .over, let found else { return nil }
            assembling = true
            let saved = await parts.save(found, in: store)
            if number == changes.known {
                guard let lists = saved else { return nil }
                return LiveChanges.Numbered(lists: lists, number: number)
            }
            if deletion != nil {
                return nil
            }
        }
        return nil
    }

    /// Goes on with a start that has waited for the lists, if they are there now. It gives them all the time that they
    /// take, since nothing waits for it: where they always need longer than a start can wait, they come all the same.
    /// No other try is begun beside it.
    func lookAgain() async {
        guard deletion == nil, standing == .noLists, !isLookingAgain, let store = started.store else { return }
        isLookingAgain = true
        let again = Task {
            await stand(look(in: store, listsWithin: nil))
            isLookingAgain = false
        }
        steps = again
        await again.value
    }

    /// Waits for the pipeline to open its runs, where a start has come that far, and tells the pages.
    func openRuns() async {
        guard standing == .opening, !isOpeningRuns, let pipeline = started.pipeline else { return }
        isOpeningRuns = true
        let isOpen = await parts.waitUntilOpen(pipeline, atMost: Self.openingLimit)
        isOpeningRuns = false
        stand(isOpen ? .recording : .pipelineNotOpen)
        await noteOwnList()
        // What the last start left is closed now, and a page may have been open all the while.
        await tellPages()
    }

    /// A start clears before it opens its runs. A change clears before it releases the hold.
    func noteOwnList() async {
        guard deletion == nil, standing == .recording, !changes.isOwed, let store = started.store else { return }
        let before = noting
        let note = Task {
            await before?.value
            await parts.noteOwnList(in: store)
        }
        noting = note
        await note.value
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
    func pullEnded() async {
        guard standing != .over, deletion == nil else { return }
        if started.pipeline != nil {
            await checkDefaultBrowser()
        }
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
        firstMinuteEnded = true
    }

    /// A pipeline that was not open in time goes on trying, and may be by now.
    private func noticeLateOpening() async {
        guard standing == .pipelineNotOpen, let pipeline = started.pipeline else { return }
        if await parts.waitUntilOpen(pipeline, atMost: Self.writingLimit) {
            stand(.recording)
            await noteOwnList()
        }
    }

    /// Does the jobs that are due, unless they are under way already. While the store's time is not known none is
    /// begun: what is stored may still move, and must not have been deleted by its age before.
    private func doJobs() async {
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
}

// MARK: - The stop

extension LiveWiring {
    /// Stops everything that was started, for good, and comes back when it has ended or when the limit of `why` is
    /// over, whichever comes first. A start under way takes no further step.
    ///
    /// Everything is taken down once, for whoever asks first. Who asks later waits for the same, each for as long as
    /// its own reason allows: a quit while Sight is being removed is not held longer than another quit.
    func stop(_ why: LiveStop) async -> LiveStopped {
        let deadline = parts.elapsed() + why.limit
        let first = ending == nil
        if standing != .over {
            standing = .over
            removalRefused = !why.keepsPlace
            minutes?.cancel()
            jobs?.cancel()
            waitForLists?.cancel()
            recordChanged?()
            browsersChanged?()
            parts.stopChanges(in: started.store)
            pages.close()
        }
        let ending = ending ?? Task { await takeDown(why) }
        self.ending = ending
        // What takes down cannot be cancelled, and is not waited for after the limit.
        guard let result = await parts.value(of: ending, until: deadline),
              parts.elapsed() < deadline, !Task.isCancelled
        else {
            if why.keepsPlace {
                removalRefused = true
            }
            return .outOfTime
        }
        // Only the first caller, on a verified close within its own time, can hand back the place.
        if first, !why.keepsPlace, case .ended = result {
            started.place = nil
        }
        if removalRefused, why.keepsPlace, case .ended = result {
            return .outOfTime
        }
        return result
    }

    /// Ends what was started, the last first, and says how it went.
    private func takeDown(_ why: LiveStop) async -> LiveStopped {
        if let store = started.store {
            await parts.prepareToQuit(store, rebuilding: why.rebuilds)
        }
        await steps?.value
        _ = await deletion?.value
        _ = await saving?.value
        await noting?.value
        _ = await edit?.value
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
        await jobs?.value
        // Only pages that were being called as the stop came: nothing else is told any more.
        await telling?.value
        var isClosed = !failedToClose
        if let store = started.store {
            isClosed = await parts.closeStore(store)
        }
        started = LiveStarted(place: started.place)
        return isClosed ? .ended(isRebuildOwed: isRebuildOwed) : .databaseStaysOpen
    }
}

extension LiveWiring {
    /// Tells the pages that the day may have new data, unless everything is being taken down. Whoever asks while they
    /// are being told waits for nothing: they are told once more after that, however many have asked, so pages that do
    /// not come back have one call and not one more each minute.
    func tellPages() async {
        guard standing != .over, deletion == nil else { return }
        recordChanged?()
        browsersChanged?()
        isTellingOwed = true
        guard telling == nil else { return }
        let telling = Task {
            while isTellingOwed, standing != .over, deletion == nil {
                isTellingOwed = false
                let generation = pages.generation
                var report = await parts.report(started)
                if standing != .recording || changes.isOwed || edit != nil {
                    report.days = nil
                }
                report.standing = standing
                report.failure = failure
                report.hold = changes.hold
                await pages.tell(report, generation: generation)
            }
            self.telling = nil
        }
        self.telling = telling
        await telling.value
    }
}
