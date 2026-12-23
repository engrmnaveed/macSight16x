// SPDX-License-Identifier: Apache-2.0

import SightVitals

/// Reports the capabilities and returns the readings the test sets, counts the requests for its capabilities, and
/// keeps every `SourceRequests` it is handed. Its answers can take time on the test's clock.
actor TableSource: MetricSource {
    /// What happened on the source, for tests of the order.
    enum Step {
        case asked, answered, read, factsRead, toldToLetGo, hasLetGo
    }

    nonisolated let id: MetricSourceID
    private let clock: ManualClock?
    private var table: SourceCapabilities
    private var readings: MetricReadings
    /// How long each request for capabilities takes on the test's clock, from the given request on.
    private var slowAsks: (from: Int, takes: Duration)?
    private var failsReads = false
    /// Why every read says the source cannot be read, or `nil` when reads work.
    private var unavailableReads: SourceUnavailableReason?
    /// Whether the source says its capabilities changed each time it is asked for them.
    private var saysChangedWhenAsked = false
    /// The facts it gives, whether reading them fails, and whether reads of them are held until the test lets them go.
    private var factsValue: (any VitalsFacts)?
    private var failsFacts = false
    private var holdsFacts = false
    private var heldFacts: [CheckedContinuation<Void, Never>] = []
    /// From which request on requests are held until the test lets them go, whether or not they are cancelled.
    private var heldFrom: Int?
    private var held: [CheckedContinuation<Void, Never>] = []
    /// How long each read takes on the test's clock.
    private var slowReads: Duration?

    /// How many times the source has been asked what it can tell.
    private(set) var asks = 0
    private(set) var reads = 0
    /// How many requests for capabilities are under way now, and the most there have been at once.
    private(set) var asksUnderWay = 0
    private(set) var mostAsksUnderWay = 0
    /// How many times its facts were read, how many reads of them are under way, and the most at once.
    private(set) var factReads = 0
    private(set) var factReadsUnderWay = 0
    private(set) var mostFactReadsUnderWay = 0
    /// Every value handed over by `connect(_:)`, oldest first.
    private(set) var received: [SourceRequests] = []
    /// For each run that asked this source: whether `connect(_:)` came before the run's first request.
    private(set) var connectedBeforeAsked: [Bool] = []
    private var asksAtLastConnect = 0
    /// How many times it was told to let go, and whether letting go is held until the test lets it end.
    private(set) var letGos = 0
    private var holdsLetGo = false
    private var heldLetGos: [CheckedContinuation<Void, Never>] = []
    nonisolated let isUsedOnlyWhileWatched: Bool
    /// Every step but `connect(_:)`, oldest first.
    private(set) var steps: [Step] = []

    init(
        _ id: MetricSourceID,
        table: SourceCapabilities = StandIn.coverage(),
        readings: MetricReadings = [StandIn.metric: .known(1)],
        clock: ManualClock? = nil,
        isUsedOnlyWhileWatched: Bool = false
    ) {
        self.id = id
        self.table = table
        self.readings = readings
        self.clock = clock
        self.isUsedOnlyWhileWatched = isUsedOnlyWhileWatched
    }

    /// How many calls of any kind have been made on it.
    var calls: Int {
        asks + reads + factReads + received.count + letGos
    }

    /// Holds letting go until `releaseLetGo()`.
    func setLetGoHeld() {
        holdsLetGo = true
    }

    /// Lets every held letting go end, and holds no more.
    func releaseLetGo() {
        holdsLetGo = false
        let waiting = heldLetGos
        heldLetGos = []
        for continuation in waiting {
            continuation.resume()
        }
    }

    func letGo() async {
        letGos += 1
        steps.append(.toldToLetGo)
        if holdsLetGo {
            await withCheckedContinuation { heldLetGos.append($0) }
        }
        steps.append(.hasLetGo)
    }

    func set(table: SourceCapabilities) {
        self.table = table
    }

    func set(readings: MetricReadings) {
        self.readings = readings
    }

    func setFailsReads(_ fails: Bool) {
        failsReads = fails
    }

    /// Makes every read that begins from now on throw `unavailable` for `reason`, once it has taken its time, or work
    /// again when `reason` is `nil`.
    func setReadsUnavailable(_ reason: SourceUnavailableReason?) {
        unavailableReads = reason
    }

    /// Makes the source say its capabilities changed from inside every request for them, as a source whose
    /// watcher fires on every look would.
    func setSaysChangedWhenAsked(_ says: Bool) {
        saysChangedWhenAsked = says
    }

    /// Makes every request for capabilities from the `first`-th on take `duration` on the test's clock. A cancelled
    /// request answers at once.
    func setAsks(from first: Int, take duration: Duration) {
        slowAsks = (first, duration)
    }

    /// Holds every request for capabilities from the `first`-th on until `releaseAsks()`, cancelled or not, as a
    /// call that never returns would hold it.
    func setAsksHeld(from first: Int) {
        heldFrom = first
    }

    /// Lets every held request answer, and holds no more, or only those from the `next`-th on.
    func releaseAsks(butHoldFrom next: Int? = nil) {
        heldFrom = next
        let waiting = held
        held = []
        for continuation in waiting {
            continuation.resume()
        }
    }

    /// Makes every read take `duration` on the test's clock, or answer at once when it is `nil`. A cancelled read
    /// answers at once.
    func setReads(take duration: Duration?) {
        slowReads = duration
    }

    func set(facts: (any VitalsFacts)?) {
        factsValue = facts
    }

    func setFailsFacts(_ fails: Bool) {
        failsFacts = fails
    }

    /// Holds every facts read from now on until `releaseFacts()`, cancelled or not.
    func setFactsHeld(_ holds: Bool) {
        holdsFacts = holds
    }

    /// Lets every held facts read answer.
    func releaseFacts() {
        let waiting = heldFacts
        heldFacts = []
        for continuation in waiting {
            continuation.resume()
        }
    }

    func readFacts() async throws(SampleFailure) -> (any VitalsFacts)? {
        steps.append(.factsRead)
        factReads += 1
        factReadsUnderWay += 1
        mostFactReadsUnderWay = max(mostFactReadsUnderWay, factReadsUnderWay)
        defer { factReadsUnderWay -= 1 }
        // The answer is what the source could tell when it was asked, however long it takes to say so.
        let answer = factsValue
        let fails = failsFacts
        if holdsFacts {
            await withCheckedContinuation { heldFacts.append($0) }
        }
        guard !fails else { throw .readFailed }
        return answer
    }

    func connect(_ requests: SourceRequests) async {
        received.append(requests)
        connectedBeforeAsked.append(false)
        asksAtLastConnect = asks
    }

    func capabilities() async -> SourceCapabilities {
        if asks == asksAtLastConnect, !connectedBeforeAsked.isEmpty {
            // The first request since the source was last connected.
            connectedBeforeAsked[connectedBeforeAsked.count - 1] = true
        }
        steps.append(.asked)
        asks += 1
        asksUnderWay += 1
        mostAsksUnderWay = max(mostAsksUnderWay, asksUnderWay)
        defer {
            asksUnderWay -= 1
            steps.append(.answered)
        }
        if saysChangedWhenAsked {
            received.last?.capabilitiesChanged()
        }
        // The answer is what the source could tell when it was asked, however long it takes to say so.
        let answer = table
        if let heldFrom, asks >= heldFrom {
            await withCheckedContinuation { held.append($0) }
        }
        if let clock, let slowAsks, asks >= slowAsks.from {
            try? await clock.sleep(until: clock.now.advanced(by: slowAsks.takes), tolerance: nil)
        }
        return answer
    }

    func sample(context _: SampleContext) async throws(SampleFailure) -> MetricReadings {
        steps.append(.read)
        reads += 1
        if let unavailableReads {
            await takeTime()
            throw .unavailable(unavailableReads)
        }
        guard !failsReads else { throw .readFailed }
        let answer = readings
        await takeTime()
        return answer
    }

    /// Takes as long as each read is to take.
    private func takeTime() async {
        if let clock, let slowReads {
            try? await clock.sleep(until: clock.now.advanced(by: slowReads), tolerance: nil)
        }
    }
}
