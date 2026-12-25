// SPDX-License-Identifier: Apache-2.0

/// The parts of a live start, each behind one call (docs/engineering/architecture.md §17).
///
/// `LiveWiring` asks for them in its order and decides everything else. What a step gives is what the steps after it
/// take, so the compiler holds most of the order, and a test holds the rest over parts that only write down what they
/// are asked. No part starts anything by itself: until it is asked, nothing is read, opened or looked at.
protocol LiveParts: Sendable {
    /// The place of the one copy of Sight that may record, held for as long as this value lives (store.md §17).
    associatedtype Place: Sendable
    /// The registry of agents and the list of browsers, checked as a pair. Neither is used without the other.
    associatedtype Lists: Sendable
    /// The open database, for the vitals and for what connects.
    associatedtype Store: Sendable
    /// The time that the pipeline runs by, which only the store can start (store.md §7).
    associatedtype FlowTime: Sendable
    /// What looks at processes and connections.
    associatedtype Sampler: Sendable
    /// The sessions of agents and bots, worked out from the processes.
    associatedtype Sessions: Sendable
    /// What joins each connection to who made it, and hands it to the store.
    associatedtype Pipeline: Sendable

    /// The clock that waits are counted on: it never goes back, and counts on while the Mac sleeps.
    func elapsed() -> Duration

    // MARK: The steps of a start, in their order

    /// Tries for the place of the copy that records, or gives `nil` where another copy has it. It throws where nobody
    /// can say: this copy then does not record either.
    func takePlace() async throws -> Place?

    /// Reads the registry and the browsers, or gives `nil` where they do not make a pair that can be used.
    func readLists() async -> Lists?

    /// Opens the database. This can take minutes, where something cleared earlier still has to leave the file.
    func openStore(in place: Place) async throws -> Store

    /// Starts the time that the pipeline runs by. `appStarted` is when the app started, on the clock of `elapsed()`:
    /// from then to the first look Sight was running and not looking, and the store says so.
    func startFlowTime(of store: Store, appStarted: Duration) async throws -> FlowTime

    /// Makes the sampler and has it look. What is seen before the store's time runs would count as an earlier start's,
    /// so it takes that time.
    func startSampler(after time: FlowTime) async -> Sampler

    /// Starts working out the sessions.
    func startSessions(_ lists: Lists, over sampler: Sampler) async -> Sessions

    /// Makes the pipeline and starts it. It then clears what the browsers of these lists left, reads what the last
    /// start left, and opens its runs (`waitUntilOpen`).
    func startPipeline(_ from: PipelineParts<Self>) async -> Pipeline

    /// Waits until the pipeline has opened its runs, and says whether it has. It ends at a limit too, and where the
    /// pipeline is stopped.
    func waitUntilOpen(_ pipeline: Pipeline, atMost limit: Duration) async -> Bool
}

/// What a pipeline is made from.
struct PipelineParts<Parts: LiveParts>: Sendable {
    let lists: Parts.Lists
    let store: Parts.Store
    let time: Parts.FlowTime
    let sampler: Parts.Sampler
    let sessions: Parts.Sessions
}

/// How a live start stands. Each that ends a start early has something of its own to say to the person.
enum LiveStanding: Sendable, Equatable, CaseIterable {
    /// Nobody has asked for it.
    case notStarted
    /// Its steps are being taken.
    case starting
    /// Another copy of Sight records. This one opens nothing and looks at nothing, for as long as it runs.
    case secondCopy
    /// The record did not open, or its time did not start. Nothing that looks was started, since nothing could be kept.
    case storeNotOpen
    /// There are no lists to tell a browser by, so nothing that looks was started. The record is open for the vitals.
    case noLists
    /// Everything looks, and the pipeline has not opened its runs yet.
    case opening
    /// Everything looks, and what is seen is stored.
    case recording
    /// The pipeline did not open its runs in time. It goes on trying; until it has, no connection is stored, and the
    /// store's time follows no correction of the clock of more than two seconds, the vitals' too.
    case pipelineNotOpen
}
