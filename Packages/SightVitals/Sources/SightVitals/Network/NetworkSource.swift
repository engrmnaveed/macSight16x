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

    private static let log = SightLog(.vitals)

    private let readers: NetworkReaders
    private var previous: NetworkSnapshot?
    private var kinds: KindsAnswer?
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
    /// It never waits for System Configuration: it uses its last answer, and asks again beside the read on the first
    /// read of a sampler run, when an interface that could be a port appears, or when the answer is a minute of
    /// sampling old. While an interface that could be a port has no answer, the totals are unknown; each interface's
    /// readings and the path's never depend on it.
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
        refreshKindsIfNeeded(for: interfaces, startingRun: context.sincePrevious == nil)
        let snapshot = NetworkSnapshot(interfaces: interfaces, listed: listedKinds(for: interfaces))
        defer { previous = snapshot }
        return NetworkReadings.make(
            current: snapshot,
            previous: previous,
            elapsed: context.continuousElapsed,
            path: readers.path()
        )
    }

    /// Reads what each interface present is: its kind, whether it is up, and its addresses. Kinds are unknown while
    /// an interface that could be a port has no answer from System Configuration.
    public func interfaces() throws(SampleFailure) -> [NetworkInterfaceFacts] {
        guard let interfaces = readers.counters(), !interfaces.isEmpty else {
            throw .unavailable(.interfaceMissing)
        }
        guard let addresses = readers.addresses() else {
            Self.log.error("Could not read the network interfaces' addresses")
            throw .readFailed
        }
        refreshKindsIfNeeded(for: interfaces)
        return NetworkInterfaceFacts.list(
            interfaces: interfaces,
            listed: listedKinds(for: interfaces),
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

    /// The last answer from System Configuration, unless an interface it was not asked about could be a port.
    /// Interfaces that went away since do not matter, and a new one whose link type is never a port's is `other`
    /// without asking (`NetworkInterfaceKind.neverPortLinkTypes`).
    private func listedKinds(for interfaces: [NetworkInterfaceCounters])
        -> Observed<[ObservedString: NetworkInterfaceKind]>
    {
        guard let kinds, unanswered(interfaces, by: kinds).isEmpty else { return .unknown(.notReported) }
        return .known(kinds.listed)
    }

    /// The interfaces that could be a port and that `kinds` was not asked about.
    private func unanswered(
        _ interfaces: [NetworkInterfaceCounters],
        by kinds: KindsAnswer
    ) -> [NetworkInterfaceCounters] {
        interfaces.filter { !kinds.names.contains($0.name) && NetworkInterfaceKind.mayBePort(linkType: $0.linkType) }
    }

    /// Asks System Configuration again, beside the read, unless a request is already under way: when there is no
    /// answer, when a sampler run starts, when an interface that could be a port has no answer, or when the answer
    /// is `kindsLifetime` of sampling old.
    private func refreshKindsIfNeeded(for interfaces: [NetworkInterfaceCounters], startingRun: Bool = false) {
        guard kindsRefresh == nil else { return }
        if !startingRun, let kinds, unanswered(interfaces, by: kinds).isEmpty, sinceKindsRefresh < Self.kindsLifetime {
            return
        }
        sinceKindsRefresh = .zero
        let names = Set(interfaces.map(\.name))
        let read = readers.kinds
        // A weak reference: a request that never returns must not keep the source, or its path monitor, alive.
        kindsRefresh = Task { [weak self] in
            let answer = await read()
            await self?.keepKinds(answer, for: names)
        }
    }

    /// Keeps a known answer and ends the request. An unknown answer is not kept: the last good one stays.
    ///
    /// A port the last answer listed, and still present when asked again, stays a port if the new answer leaves it
    /// out, so a short answer cannot quietly drop a port from totals that read as known.
    private func keepKinds(_ answer: Observed<[ObservedString: NetworkInterfaceKind]>, for names: Set<ObservedString>) {
        kindsRefresh = nil
        guard case var .known(listed) = answer else { return }
        for (name, kind) in kinds?.listed ?? [:]
            where kind.countsTowardTotals && listed[name] == nil && names.contains(name)
        {
            listed[name] = kind
        }
        kinds = KindsAnswer(names: names, listed: listed)
    }
}

/// System Configuration's kinds by name, and the interfaces present when it was asked.
private struct KindsAnswer {
    let names: Set<ObservedString>
    let listed: [ObservedString: NetworkInterfaceKind]
}
