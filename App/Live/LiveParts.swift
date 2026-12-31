// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore

/// Migration failed and its pool also failed to close. Retain the recording place.
struct LiveCloseFailure: Error {}

/// The parts of a live start, each behind one call (docs/engineering/architecture.md §17).
///
/// `LiveWiring` asks for them in its order and decides everything else. What a step gives is what the steps after it
/// take, so the compiler holds most of the order, and a test holds the rest over parts that only write down what they
/// are asked. No part starts anything by itself: until it is asked, nothing is read, opened or looked at.
///
/// **What the wiring relies on and cannot check.** Every step but `readLists` has to come back by itself: nothing else
/// limits it, and what stands after it waits. And a part that was stopped takes a call that comes to it a moment later,
/// and does nothing: a stop does not wait for a change of the lists, nor for what waits to be written.
protocol LiveParts: Sendable {
    /// This copy's place among those that are open.
    associatedtype Place: LivePlace
    /// The registry of agents and the list of browsers, checked as a pair. Neither is used without the other.
    associatedtype Lists: Sendable
    associatedtype Reading: Sendable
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

    // MARK: Time

    /// The clock that waits are counted on: it never goes back, and counts on while the Mac sleeps.
    func elapsed() -> Duration

    /// Waits until a moment of that clock, or throws where the task is cancelled before it.
    func sleep(until moment: Duration) async throws

    // MARK: The steps of a start, in their order

    /// Says that this copy is open, and tries for the place of the one that records. It throws where nobody can say
    /// whether another has that: this copy then does not record either.
    func takePlace() async throws -> Place

    /// Opens the database. This can take minutes, where something cleared earlier still has to leave the file.
    func openStore(in place: Place) async throws -> Store

    /// Reads the registry and the browsers, those that a person added to the record's own list among them, or gives
    /// `nil` where they do not make a pair that can be used. A start and a change wait for it for some seconds and no
    /// longer. A stop does not wait for it either, so the database can be closed under it: it then has nothing to give.
    func readLists(in store: Store, asking: @Sendable () async -> DefaultBrowser?) async -> Reading?
    func save(_ reading: Reading, in store: Store) async -> Lists?
    func noteOwnList(in store: Store) async
    func defaultBrowser() async -> DefaultBrowser
    func differs(_ named: DefaultBrowser, in store: Store, refreshing: Bool) -> Bool
    func unavailable()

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
    func startPipeline(_ from: PipelineParts<Self>, changed: @escaping @Sendable () -> Void) async -> Pipeline

    /// Has the stored days be read for the pages by these lists from now on. Nothing stored is read for a page until
    /// this was asked once, and it is asked only with lists that the pipeline has: a browser that only the pipeline
    /// knew would be shown with where it connects.
    func readDays(by lists: Lists, over sampler: Sampler) async
    func report(_ started: LiveStarted<Self>) async -> LiveReport

    /// Waits until the pipeline has opened its runs, and says whether it has. It ends at a limit too, and where the
    /// pipeline is stopped.
    func waitUntilOpen(_ pipeline: Pipeline, atMost limit: Duration) async -> Bool

    // MARK: The minute

    /// Takes the vitals' closed minutes from their sampler and stores them, once a minute until the task is cancelled.
    ///
    /// `work` is called when each pull is over, also one that failed, and the next pull waits for it for some seconds
    /// and no longer. So `work` begins beside no pull, and can be called again while an earlier call goes on. Once the
    /// task is cancelled it is not called any more; a call that is under way is cancelled with it, and waited for.
    func pullEachMinute(into store: Store, then work: @escaping @Sendable () async -> Void) async

    /// Has the pipeline write what waits, and says whether the store was done with it within the limit. While the
    /// store clears what a browser left, this waits for that.
    func writeWhatWaits(_ pipeline: Pipeline, atMost limit: Duration) async -> Bool

    /// The time everything in the store is dated by, or `nil` while it is not known: before the first pull, and in the
    /// minutes after it in which a correction of the clock can still move it.
    func storeTime(of store: Store) -> Date?

    /// Does the work on the stored connections that is due: what is too old goes, and days are added up.
    func runJobs(in store: Store, at time: Date) async
    func retryCleanup(in store: Store) async

    // MARK: A change of the lists

    /// Has nothing written of what connects from now on, until `goOnWriting()`: a change of the lists is known and the
    /// pipeline does not go by it, so nobody can say of a program that it is no browser.
    ///
    /// What is seen waits in the pipeline, as while a store takes nothing, and the pipeline goes over it by the new
    /// lists before it is written. It holds for a pipeline that is made after this too, and through a stop: what waits
    /// then is lost. A write that is under way may end, since a change clears what the store has.
    func holdWriting(in store: Store?)
    func failedAttempt(in store: Store?)

    /// The pipeline goes by the lists as they are, so what waits may be written.
    func goOnWriting(_ pipeline: Pipeline, by lists: Lists) async -> Bool

    /// Has the pipeline and the sessions go by other lists, and says whether they took them. The store then clears
    /// where a new browser connected, which this does not wait for and `writeWhatWaits` does.
    func change(_ pipeline: Pipeline, _ sessions: Sessions, to lists: Lists) async -> Bool

    // MARK: The steps of a stop, in their order

    func stopChanges(in store: Store?)
    func prepareToQuit(_ store: Store, rebuilding: Bool) async

    /// Ends the pipeline: it hands over what it holds, and the store takes what waits. With `rebuilding` it then tries
    /// once to rebuild the store's files, if that is owed for something cleared. It says whether that is owed still.
    func stopPipeline(_ pipeline: Pipeline, rebuilding: Bool) async -> Bool

    /// Ends the working out of the sessions.
    func stopSessions(_ sessions: Sessions) async

    /// Has the sampler look no more.
    func stopSampler(_ sampler: Sampler) async

    /// Closes the database, and says whether every connection to it is seen to be closed: its files may be deleted only
    /// then (store.md §18). Nothing writes to it after this.
    func closeStore(_ store: Store) async -> Bool
}

/// The place of a copy of Sight among those that are open over the same record (store.md §17). The others can see that
/// this copy is open for as long as this value lives, and no longer, so it is kept also where this copy may not record:
/// one that is being removed asks whether another is open.
protocol LivePlace: Sendable {
    /// Whether this is the one copy that may open the database and record.
    var mayRecord: Bool { get }
}

/// What a pipeline is made from.
struct PipelineParts<Parts: LiveParts>: Sendable {
    let lists: Parts.Lists
    let store: Parts.Store
    let time: Parts.FlowTime
    let sampler: Parts.Sampler
    let sessions: Parts.Sessions
}

/// What a start has come to have, in the order of its steps.
struct LiveStarted<Parts: LiveParts>: Sendable {
    var place: Parts.Place?
    var store: Parts.Store?
    var sampler: Parts.Sampler?
    var sessions: Parts.Sessions?
    var pipeline: Parts.Pipeline?
}

/// What the pages are told of what is stored, on the main actor. They read by themselves, and only what can be seen.
struct LivePages: Sendable {
    /// The day may have new data. It is said whether or not there is any, so a page that reads for it is never older
    /// than its last minute. With it comes why nothing of what connects is being stored, or `nil` where it is: a page
    /// of connections has to say so, or its day would look like a quiet one.
    let dayHasNewData: @MainActor @Sendable (LiveHold?) -> Void
    var status: (@MainActor @Sendable (LiveReport) -> Void)?
}

/// Why nothing of what connects is being stored though everything looks.
enum LiveHold: Sendable, Equatable, CaseIterable {
    case defaultBrowserUnknown
    /// It is tried again each minute, and most often comes to its end by itself.
    case forLists
    /// Many tries have come to nothing. It is still tried, and nobody can say that it will end while Sight runs.
    case forListsSinceLong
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
    /// There are no lists to tell a browser by, or none came in time, so nothing that looks was started. The record is
    /// open and the vitals are stored. Each minute reads the lists again, and the start goes on once they are there.
    case noLists
    /// Everything looks, and the pipeline has not opened its runs yet.
    case opening
    /// Everything looks, and what is seen is stored, but while a change of the lists is not in force (`LiveHold`).
    case recording
    /// The pipeline did not open its runs in time. It goes on trying; until it has, no connection is stored, and the
    /// store's time follows no correction of the clock of more than two seconds, the vitals' too.
    case pipelineNotOpen
    /// It was asked to stop. Nothing is started from then on, and what was started is ended.
    case over
}

/// Why a live start is stopped, for good. "Delete everything" is none of these: Sight goes on looking after it.
enum LiveStop: Sendable, Hashable, CaseIterable {
    /// Sight quits.
    case quit
    /// Sight is removed, and what it recorded stays on this Mac.
    case uninstallKeepingRecord
    /// Sight is removed, and what it recorded with it.
    case uninstallDeletingRecord

    /// How long whoever asks waits at the most. What is still under way then is left as it is: a quit ends it with the
    /// app, and the next start finds what was stored until then, with a gap for the rest.
    var limit: Duration {
        switch self {
        case .quit: .seconds(2)
        case .uninstallKeepingRecord, .uninstallDeletingRecord: .seconds(10)
        }
    }

    /// Whether what is owed to the store's files is tried now. A quit has no time for it, and the next start does it.
    /// Where the record goes there is nothing to do it for. Where it stays, no start will come.
    var rebuilds: Bool {
        self == .uninstallKeepingRecord
    }

    /// Whether the place of the copy that records is kept until the process ends. While Sight is being removed no
    /// other copy may begin to record.
    var keepsPlace: Bool {
        self != .quit
    }
}

/// How a stop went. The files of the record may be deleted after `ended` and after nothing else.
enum LiveStopped: Sendable, Equatable {
    /// Everything ended within the limit, and no connection to the database is open. `isRebuildOwed` is whether the
    /// store's files may still hold a copy of something that was cleared, or `nil` where there was no pipeline to ask.
    case ended(isRebuildOwed: Bool?)
    /// Everything ended within the limit but the database, which a connection still has open. It stays so for as long
    /// as this copy runs.
    case databaseStaysOpen
    /// The limit was over first. What was still under way goes on, and nobody can say yet how it ends.
    case outOfTime
}
