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

    private static let log = SightLog(.vitals)

    private let path = NetworkPathWatcher()
    private var previous: NetworkSnapshot?
    private var kinds: (names: Set<ObservedString>, listed: [ObservedString: NetworkInterfaceKind])?

    /// Makes the source and starts watching the network path.
    public init() {}

    /// What the source can tell: every network metric, unless the interface MIB is missing or answers for no
    /// interface. Every Mac has a loopback interface, so a working MIB always has a row.
    public func capabilities() -> SourceCapabilities {
        guard let interfaces = NetworkCounterReader.read(), !interfaces.isEmpty else {
            return .unavailable(.interfaceMissing)
        }
        return Self.available
    }

    /// Reads every interface's counters and the path's state, and works out rates since the previous read.
    public func sample(context: SampleContext) async throws(SampleFailure) -> MetricReadings {
        guard let interfaces = NetworkCounterReader.read(), !interfaces.isEmpty else {
            Self.log.error("The interface MIB answered for no network interface")
            throw .unavailable(.interfaceMissing)
        }
        let snapshot = await NetworkSnapshot(interfaces: interfaces, listed: listedKinds(for: interfaces))
        defer { previous = snapshot }
        return NetworkReadings.make(
            current: snapshot,
            previous: previous,
            elapsed: context.continuousElapsed,
            path: path.latest
        )
    }

    /// Reads what each interface present is: its kind, whether it is up, and its addresses.
    public func interfaces() async throws(SampleFailure) -> [NetworkInterfaceFacts] {
        guard let interfaces = NetworkCounterReader.read(), !interfaces.isEmpty,
              let addresses = NetworkAddressReader.read()
        else {
            Self.log.error("Could not read the network interfaces or their addresses")
            throw .readFailed
        }
        return await NetworkInterfaceFacts.list(
            interfaces: interfaces,
            listed: listedKinds(for: interfaces),
            addresses: addresses
        )
    }

    /// System Configuration's kinds by name, read again only when the set of interface names changed since the last
    /// answer. An unknown answer is not kept, so the next read asks again.
    private func listedKinds(
        for interfaces: [NetworkInterfaceCounters]
    ) async -> Observed<[ObservedString: NetworkInterfaceKind]> {
        let names = Set(interfaces.map(\.name))
        if let kinds, kinds.names == names {
            return .known(kinds.listed)
        }
        let listed = await NetworkKindReader.read()
        if case let .known(listed) = listed {
            kinds = (names, listed)
        }
        return listed
    }
}
