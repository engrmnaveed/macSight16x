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

    private let parts: Parts

    /// How the start stands.
    private(set) var standing = LiveStanding.notStarted

    /// What was started, each kept from the moment it is there. Nothing else holds the place, so it is given back when
    /// this value goes, or when the copy ends in whatever way.
    private(set) var started = Started()

    /// The steps of the start, while they are taken.
    private var steps: Task<LiveStanding, Never>?

    /// The one taking down, which says whether a rebuild is owed still, if there is somebody to ask.
    private var ending: Task<Bool?, Never>?

    /// What a start has come to have, in the order of its steps.
    struct Started {
        var place: Parts.Place?
        var store: Parts.Store?
        var sampler: Parts.Sampler?
        var sessions: Parts.Sessions?
        var pipeline: Parts.Pipeline?
    }

    /// Makes the wiring. It asks the parts for nothing until `start()`.
    init(parts: Parts) {
        self.parts = parts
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
        guard standing == .opening, let pipeline = started.pipeline else { return }
        let isOpen = await parts.waitUntilOpen(pipeline, atMost: Self.openingLimit)
        stand(isOpen ? .recording : .pipelineNotOpen)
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
            guard let place = try await parts.takePlace() else { return .secondCopy }
            started.place = place
            guard standing != .over else { return .over }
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
        return .opening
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
            await answer.yield(LiveStopped(isInTime: true, isRebuildOwed: ending.value))
        }
        let limited = Task { [parts] in
            guard await (try? parts.sleep(until: limit)) != nil else { return }
            answer.yield(LiveStopped(isInTime: false, isRebuildOwed: nil))
        }
        defer { limited.cancel() }
        for await stopped in answers {
            return stopped
        }
        return LiveStopped(isInTime: false, isRebuildOwed: nil)
    }

    /// Ends what was started, the last first, and says whether a rebuild of the store's files is owed still.
    private func takeDown(_ why: LiveStop) async -> Bool? {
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
        if let store = started.store {
            await parts.closeStore(store)
        }
        // Last of all, and only once the database is closed: from then on another copy may open it.
        started = Started(place: why.keepsPlace ? started.place : nil)
        return isRebuildOwed
    }
}
