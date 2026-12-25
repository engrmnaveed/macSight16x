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

    /// Starts everything that records, and comes back once the pipeline has opened its runs or the start has ended
    /// early. Asked for a second time it does nothing.
    func start() async {
        guard standing == .notStarted else { return }
        standing = .starting
        // Before anything that can take time: the minutes that the database may need are not looked at, and the store
        // is told so.
        let appStarted = parts.elapsed()
        standing = await takeSteps(appStarted: appStarted)
        guard let pipeline = started.pipeline else { return }
        let isOpen = await parts.waitUntilOpen(pipeline, atMost: Self.openingLimit)
        standing = isOpen ? .recording : .pipelineNotOpen
    }

    /// Takes the steps up to the pipeline, and says how the start stands then.
    private func takeSteps(appStarted: Duration) async -> LiveStanding {
        do {
            // First of all. A copy that is not the first may not even open the database: its opening alone can change
            // the file under the copy that records.
            guard let place = try await parts.takePlace() else { return .secondCopy }
            started.place = place
            let lists = await parts.readLists()
            // Also without the lists: the vitals are stored in the same database.
            let store = try await parts.openStore(in: place)
            started.store = store
            // Without a list nobody can tell a browser, and where a browser connects is never stored.
            guard let lists else { return .noLists }
            let time = try await parts.startFlowTime(of: store, appStarted: appStarted)
            let sampler = await parts.startSampler(after: time)
            started.sampler = sampler
            let sessions = await parts.startSessions(lists, over: sampler)
            started.sessions = sessions
            started.pipeline = await parts.startPipeline(
                PipelineParts(lists: lists, store: store, time: time, sampler: sampler, sessions: sessions)
            )
            return .opening
        } catch {
            return .storeNotOpen
        }
    }
}
