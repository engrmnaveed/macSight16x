// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The network source: bytes and rates for each interface and in total, and whether the Mac is connected.
///
/// It reads counters the system already keeps and asks the system's path monitor about connectivity. It makes no
/// network call of its own. What each figure means is in `NetworkMetrics`; how it is read and checked is in
/// docs/engineering/vitals/network.md. The facts about each interface are read with `interfaces()`; the sampler reads
/// them through `readFacts()` when they may have changed, and keeps them (docs/engineering/architecture.md §6.4).
/// When the network path changes, the source asks for a read at the next whole second and for its facts.
public actor NetworkSource: MetricSource {
    /// Names this source.
    public nonisolated let id = NetworkMetrics.source

    /// What the source tells when it can read: every network metric, as the system reports it.
    static let available = SourceCapabilities(
        coverage: Dictionary(uniqueKeysWithValues: NetworkMetrics.all.map { ($0, .exact) })
    )

    /// How much of the sampler's time may pass before System Configuration is asked again, even if no interface
    /// came or went: a port can appear in the interface MIB before System Configuration lists it.
    static let kindsLifetime: Duration = .seconds(60)

    /// How much of the sampler's time a request to System Configuration may take before the source stops waiting
    /// for it. An answer took 1.4 to 8 ms when measured, so a request still under way after ten seconds of sampling
    /// is stuck (docs/engineering/vitals/network.md §3).
    static let kindsPatience: Duration = .seconds(10)

    /// How many answers in a row may leave out a port the source already knows, while its interface stays present,
    /// before the port is dropped. A short answer does not lower the totals; a lasting change is followed.
    static let keptPortAnswers = 2

    private static let log = SightLog(.vitals)

    private let readers: NetworkReaders
    private var previous: NetworkSnapshot?
    private var kinds = NetworkKindsAnswer()
    /// The interfaces the last read or facts read listed, and whether each was up, to say when they change.
    private var interfacesSeen: [ObservedString: Bool]?
    private var requests: SourceRequests?
    private var kindsRefresh: Task<Void, Never>?
    private var sinceKindsRefresh: Duration = .zero
    /// The sampler's time since the request under way was made.
    private var sinceKindsRequest: Duration = .zero

    /// Makes the source and starts watching the network path.
    public init() {
        self.init(readers: .system())
    }

    /// Makes a source that reads the system through `readers`.
    init(readers: NetworkReaders) {
        self.readers = readers
    }

    /// What the source can tell: every network metric, unless the interface MIB is missing or answers for no
    /// interface. Every Mac has a loopback interface, so a working MIB always has a row.
    public func capabilities() -> SourceCapabilities {
        guard let interfaces = readers.counters(), !interfaces.isEmpty else {
            return .unavailable(.interfaceMissing)
        }
        refreshKindsIfNeeded(for: interfaces)
        return Self.available
    }

    /// Keeps the way to say that the source's facts changed, and hands it to the path watcher, so that a change of
    /// the network path asks for a read at the next whole second and for the facts. What the reads saw is kept from
    /// one run to the next, not cleared here: the source's first read notes what it saw, and every read after it, in
    /// this run or a later one, says the facts changed when they differ from what the read or facts read before it
    /// saw.
    public func connect(_ requests: SourceRequests) async {
        self.requests = requests
        readers.connectEvents(requests)
    }

    /// Reads every interface's counters and the path's state, and works out rates since the previous read.
    ///
    /// It never waits for System Configuration. It asks beside the read about every interface it has no answer for,
    /// on the first read of a sampler run, and when its answer is a minute of sampling old. A new interface whose
    /// link type may be a port's leaves the totals unknown until the answer comes; each interface's readings and the
    /// path's never depend on it. A request still under way after `kindsPatience` of sampling is given up, so a
    /// call that never returns does not stop the source from asking again.
    public func sample(context: SampleContext) throws(SampleFailure) -> MetricReadings {
        guard let interfaces = readers.counters(), !interfaces.isEmpty else {
            Self.log.error("The interface MIB answered for no network interface")
            throw .unavailable(.interfaceMissing)
        }
        // An interface that came or went, or went up or down, changes the facts. The order of the list does not.
        let present = Self.upOrDown(interfaces)
        if let seen = interfacesSeen, seen != present {
            requests?.factsChanged()
        }
        interfacesSeen = present
        if let since = context.sincePrevious {
            sinceKindsRefresh += since
            sinceKindsRequest += since
        }
        giveUpStuckKindsRequest()
        // A read with no previous one starts a sampler run: time while the sampler was stopped never counted toward
        // the answer's age, so ask again.
        let interfaceKinds = kinds(of: interfaces, startingRun: context.sincePrevious == nil)
        let snapshot = NetworkSnapshot(interfaces: interfaces, kinds: interfaceKinds)
        defer { previous = snapshot }
        return NetworkReadings.make(
            current: snapshot,
            previous: previous,
            elapsed: context.continuousElapsed,
            path: readers.path()
        )
    }

    /// The interfaces present, as facts for the sampler to keep. Which interfaces it lists, and whether each is up,
    /// is noted as seen, as a read's list is, so the read after it says the facts changed only if it finds
    /// something else.
    public func readFacts() async throws(SampleFailure) -> (any VitalsFacts)? {
        let (facts, present) = try listInterfaces()
        interfacesSeen = present
        return NetworkFacts(interfaces: facts)
    }

    /// Reads what each interface present is: its kind, whether it is up, and its addresses. A new interface whose
    /// link type may be a port's has an unknown kind until System Configuration answers about it.
    public func interfaces() throws(SampleFailure) -> [NetworkInterfaceFacts] {
        try listInterfaces().facts
    }

    /// Each interface present, as facts, and whether each is up, by name, as a read notes it.
    private func listInterfaces(
    ) throws(SampleFailure) -> (facts: [NetworkInterfaceFacts], present: [ObservedString: Bool]) {
        guard let interfaces = readers.counters(), !interfaces.isEmpty else {
            throw .unavailable(.interfaceMissing)
        }
        guard let addresses = readers.addresses() else {
            Self.log.error("Could not read the network interfaces' addresses")
            throw .readFailed
        }
        let facts = NetworkInterfaceFacts.list(
            interfaces: interfaces,
            kinds: kinds(of: interfaces),
            addresses: addresses
        )
        return (facts, Self.upOrDown(interfaces))
    }

    /// Whether each interface present is up, by name. A name listed twice is up if either entry is, whatever the order.
    private static func upOrDown(_ interfaces: [NetworkInterfaceCounters]) -> [ObservedString: Bool] {
        Dictionary(interfaces.map { ($0.name, $0.isUp) }, uniquingKeysWith: { $0 || $1 })
    }

    /// Whether a request to System Configuration is under way. For tests.
    var isAskingForKinds: Bool {
        kindsRefresh != nil
    }

    /// Waits until a request to System Configuration that is under way has ended, or until the caller is cancelled,
    /// as when a test's time limit is reached: a request that never ends then fails the test instead of keeping the
    /// test process from ever ending. For tests.
    func waitForKinds() async {
        while kindsRefresh != nil, !Task.isCancelled {
            await Task.yield()
        }
    }

    /// Each present interface's kind, after forgetting interfaces that went away, so that a name that comes back is
    /// a new interface. Asks System Configuration again, beside the read, when needed.
    private func kinds(
        of interfaces: [NetworkInterfaceCounters],
        startingRun: Bool = false
    ) -> [ObservedString: Observed<NetworkInterfaceKind>] {
        kinds.keepOnly(Set(interfaces.map(\.name)))
        refreshKindsIfNeeded(for: interfaces, startingRun: startingRun)
        return NetworkInterfaceKind.kinds(of: interfaces, answered: kinds.answered, listed: kinds.listed)
    }

    /// Asks System Configuration again, beside the read, unless a request is already under way: when an interface
    /// present has no answer, whatever its link type, when a sampler run starts, or when the answer is
    /// `kindsLifetime` of sampling old.
    private func refreshKindsIfNeeded(for interfaces: [NetworkInterfaceCounters], startingRun: Bool = false) {
        guard kindsRefresh == nil else { return }
        let names = Set(interfaces.map(\.name))
        if !startingRun, names.isSubset(of: kinds.answered), sinceKindsRefresh < Self.kindsLifetime {
            return
        }
        sinceKindsRefresh = .zero
        sinceKindsRequest = .zero
        let read = readers.kinds
        kinds.request(names)
        // A weak reference: a request that never returns must not keep the source, or its path monitor, alive.
        kindsRefresh = Task { [weak self] in
            let answer = await read()
            await self?.keepKinds(answer)
        }
    }

    /// Stops waiting for a request that has been under way for `kindsPatience` of the sampler's time: the source
    /// keeps no clock, so the time comes from the reads. The request then ends with no answer, the last good answer
    /// stays, and a later read asks again. While the stuck call still holds the reader, each new request fails at
    /// once; when the call returns, the next request is answered.
    private func giveUpStuckKindsRequest() {
        guard let kindsRefresh, sinceKindsRequest >= Self.kindsPatience else { return }
        kindsRefresh.cancel()
    }

    /// Keeps a known answer and ends the request. An unknown answer is not kept: the last good one stays.
    ///
    /// The answer covers only the interfaces present since the request was made. A port the source knew stays a
    /// port if the new answer leaves it out, through `keptPortAnswers` such answers in a row, so a short answer
    /// cannot lower totals that read as known.
    private func keepKinds(_ answer: Observed<[ObservedString: NetworkInterfaceKind]>) {
        kindsRefresh = nil
        kinds.receive(answer, keepingPortsFor: Self.keptPortAnswers)
        // An answer about the interfaces' kinds can change the facts; the sampler publishes only a change.
        if case .known = answer {
            requests?.factsChanged()
        }
    }

    public func discardAnswer() async {
        previous = nil
    }
}
