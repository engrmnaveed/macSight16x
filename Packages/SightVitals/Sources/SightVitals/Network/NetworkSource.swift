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
        refreshKindsIfNeeded(for: Set(interfaces.map(\.name)))
        return Self.available
    }

    /// Reads every interface's counters and the path's state, and works out rates since the previous read.
    ///
    /// It never waits for System Configuration: it uses its last answer for the same interfaces, and asks again
    /// beside the read when interfaces came or went or the answer is a minute of sampling old. Until an answer for
    /// these interfaces arrives, the totals are unknown; each interface's readings and the path's never depend on it.
    public func sample(context: SampleContext) throws(SampleFailure) -> MetricReadings {
        guard let interfaces = readers.counters(), !interfaces.isEmpty else {
            Self.log.error("The interface MIB answered for no network interface")
            throw .unavailable(.interfaceMissing)
        }
        if let since = context.sincePrevious {
            sinceKindsRefresh += since
        }
        let names = Set(interfaces.map(\.name))
        refreshKindsIfNeeded(for: names)
        let snapshot = NetworkSnapshot(interfaces: interfaces, listed: listedKinds(for: names))
        defer { previous = snapshot }
        return NetworkReadings.make(
            current: snapshot,
            previous: previous,
            elapsed: context.continuousElapsed,
            path: readers.path()
        )
    }

    /// Reads what each interface present is: its kind, whether it is up, and its addresses. A kind is unknown until
    /// System Configuration has answered for the interfaces present.
    public func interfaces() throws(SampleFailure) -> [NetworkInterfaceFacts] {
        guard let interfaces = readers.counters(), !interfaces.isEmpty else {
            throw .unavailable(.interfaceMissing)
        }
        guard let addresses = readers.addresses() else {
            Self.log.error("Could not read the network interfaces' addresses")
            throw .readFailed
        }
        let names = Set(interfaces.map(\.name))
        refreshKindsIfNeeded(for: names)
        return NetworkInterfaceFacts.list(interfaces: interfaces, listed: listedKinds(for: names), addresses: addresses)
    }

    /// Whether a request to System Configuration is under way. For tests.
    var isAskingForKinds: Bool {
        kindsRefresh != nil
    }

    /// Waits until a request to System Configuration that is under way has been answered. For tests.
    func waitForKinds() async {
        await kindsRefresh?.value
    }

    /// The last answer from System Configuration, if it was for exactly these interfaces; otherwise unknown, since
    /// an interface it was not asked about might be a port.
    private func listedKinds(for names: Set<ObservedString>) -> Observed<[ObservedString: NetworkInterfaceKind]> {
        guard let kinds, kinds.names == names else { return .unknown(.notReported) }
        return .known(kinds.listed)
    }

    /// Asks System Configuration again, beside the read, when there is no answer for these interfaces or the answer
    /// is `kindsLifetime` old, unless a request is already under way.
    private func refreshKindsIfNeeded(for names: Set<ObservedString>) {
        guard kindsRefresh == nil else { return }
        if let kinds, kinds.names == names, sinceKindsRefresh < Self.kindsLifetime {
            return
        }
        sinceKindsRefresh = .zero
        let read = readers.kinds
        kindsRefresh = Task {
            let answer = await read()
            self.keepKinds(answer, for: names)
        }
    }

    /// Keeps a known answer and ends the request. An unknown answer is not kept: the last good one stays, and the
    /// next read asks again if it does not fit the interfaces present.
    private func keepKinds(_ answer: Observed<[ObservedString: NetworkInterfaceKind]>, for names: Set<ObservedString>) {
        if case let .known(listed) = answer {
            kinds = KindsAnswer(names: names, listed: listed)
        }
        kindsRefresh = nil
    }
}

/// System Configuration's kinds by name, and the interfaces present when it was asked.
private struct KindsAnswer {
    let names: Set<ObservedString>
    let listed: [ObservedString: NetworkInterfaceKind]
}
