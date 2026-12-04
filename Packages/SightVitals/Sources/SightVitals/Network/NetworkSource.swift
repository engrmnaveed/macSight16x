// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The network source: bytes and rates for each interface and in total, and whether the Mac is connected.
///
/// It reads counters the system already keeps and asks the system's path monitor about connectivity. It makes no
/// network call of its own. What each figure means is in `NetworkMetrics`; how it is read and checked is in
/// docs/engineering/vitals/network.md. The facts about each interface are read on request, with `interfaces()`.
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

    /// How many answers in a row may leave out a port the source already knows, while its interface stays present,
    /// before the port is dropped. A short answer does not lower the totals; a lasting change is followed.
    static let keptPortAnswers = 2

    private static let log = SightLog(.vitals)

    private let readers: NetworkReaders
    private var previous: NetworkSnapshot?
    private var kinds = NetworkKindsAnswer()
    private var kindsRefresh: Task<Void, Never>?
    private var sinceKindsRefresh: Duration = .zero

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

    /// Reads every interface's counters and the path's state, and works out rates since the previous read.
    ///
    /// It never waits for System Configuration. It asks beside the read about every interface it has no answer for,
    /// on the first read of a sampler run, and when its answer is a minute of sampling old. A new interface whose
    /// link type may be a port's leaves the totals unknown until the answer comes; each interface's readings and the
    /// path's never depend on it.
    public func sample(context: SampleContext) throws(SampleFailure) -> MetricReadings {
        guard let interfaces = readers.counters(), !interfaces.isEmpty else {
            Self.log.error("The interface MIB answered for no network interface")
            throw .unavailable(.interfaceMissing)
        }
        if let since = context.sincePrevious {
            sinceKindsRefresh += since
        }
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

    /// Reads what each interface present is: its kind, whether it is up, and its addresses. A new interface whose
    /// link type may be a port's has an unknown kind until System Configuration answers about it.
    public func interfaces() throws(SampleFailure) -> [NetworkInterfaceFacts] {
        guard let interfaces = readers.counters(), !interfaces.isEmpty else {
            throw .unavailable(.interfaceMissing)
        }
        guard let addresses = readers.addresses() else {
            Self.log.error("Could not read the network interfaces' addresses")
            throw .readFailed
        }
        return NetworkInterfaceFacts.list(
            interfaces: interfaces,
            kinds: kinds(of: interfaces),
            addresses: addresses
        )
    }

    /// Whether a request to System Configuration is under way. For tests.
    var isAskingForKinds: Bool {
        kindsRefresh != nil
    }

    /// Waits until a request to System Configuration that is under way has been answered. For tests.
    func waitForKinds() async {
        await kindsRefresh?.value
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
        let read = readers.kinds
        // A weak reference: a request that never returns must not keep the source, or its path monitor, alive.
        kindsRefresh = Task { [weak self] in
            let answer = await read()
            await self?.keepKinds(answer, for: names)
        }
    }

    /// Keeps a known answer and ends the request. An unknown answer is not kept: the last good one stays.
    ///
    /// A port the source knew, still present when asked again, stays a port if the new answer leaves it out, through
    /// `keptPortAnswers` such answers in a row, so a short answer cannot lower totals that read as known.
    private func keepKinds(_ answer: Observed<[ObservedString: NetworkInterfaceKind]>, for names: Set<ObservedString>) {
        kindsRefresh = nil
        guard case let .known(listed) = answer else { return }
        kinds = kinds.updated(with: listed, for: names, keepingPortsFor: Self.keptPortAnswers)
    }
}
