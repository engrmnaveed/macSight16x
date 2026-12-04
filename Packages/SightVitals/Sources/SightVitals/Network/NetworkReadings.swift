// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Turns two reads of the network source into readings: a pure function of the snapshots, the time between them and
/// the path monitor's latest answer.
enum NetworkReadings {
    /// The readings for one read.
    ///
    /// - Each interface present gets its two counters, always known, and its two rates. A rate is known only when the
    ///   previous read saw an interface of the same name, `elapsed` is known and positive, and the counter did not go
    ///   backwards. A counter that went backwards (the interface was reset, or a new one took the name) starts a new
    ///   history: that read's rate is unknown, never negative, and no wrap is assumed.
    /// - The total counters are the sums over the counted interfaces, known only when the previous read counted the
    ///   same interfaces and none of their counters went backwards. The total rates are known only when the same
    ///   interfaces were counted in both reads and each has a known rate. Both are unknown when the kinds are.
    /// - The path's state is unknown until the monitor has answered; expensive and constrained are known only while
    ///   connected.
    static func make(
        current: NetworkSnapshot,
        previous: NetworkSnapshot?,
        elapsed: Duration?,
        path: NetworkPathState?
    ) -> MetricReadings {
        var readings: MetricReadings = [:]
        let seconds = elapsed.map { $0 / .seconds(1) }.flatMap { $0 > 0 ? $0 : nil }
        let interfaces = unique(current.interfaces)
        let before = Dictionary(
            unique(previous?.interfaces ?? []).map { ($0.name, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        var receivedRates: [ObservedString: Observed<Double>] = [:]
        var sentRates: [ObservedString: Observed<Double>] = [:]
        for interface in interfaces {
            let instance = MetricInstance.named(interface.name)
            let earlier = before[interface.name]
            let receivedRate = rate(from: earlier?.received, to: interface.received, seconds: seconds)
            let sentRate = rate(from: earlier?.sent, to: interface.sent, seconds: seconds)
            receivedRates[interface.name] = receivedRate
            sentRates[interface.name] = sentRate
            readings[MetricID(NetworkMetrics.interfaceReceived, instance: instance)] =
                .known(Double(interface.received))
            readings[MetricID(NetworkMetrics.interfaceSent, instance: instance)] = .known(Double(interface.sent))
            readings[MetricID(NetworkMetrics.interfaceReceivedRate, instance: instance)] = receivedRate
            readings[MetricID(NetworkMetrics.interfaceSentRate, instance: instance)] = sentRate
        }

        switch current.counted {
        case let .known(counted):
            let members = interfaces.filter { counted.contains($0.name) }
            let sameSet = previous?.counted == .known(counted)
            readings[MetricID(NetworkMetrics.received)] = sum(members, \.received, sameSet: sameSet, before: before)
            readings[MetricID(NetworkMetrics.sent)] = sum(members, \.sent, sameSet: sameSet, before: before)
            readings[MetricID(NetworkMetrics.receivedRate)] = total(members.map { receivedRates[$0.name] }, sameSet)
            readings[MetricID(NetworkMetrics.sentRate)] = total(members.map { sentRates[$0.name] }, sameSet)
        case .unknown:
            for name in [
                NetworkMetrics.received,
                NetworkMetrics.sent,
                NetworkMetrics.receivedRate,
                NetworkMetrics.sentRate,
            ] {
                readings[MetricID(name)] = .unknown(.notReported)
            }
        }

        readings.merge(pathReadings(path), uniquingKeysWith: { _, new in new })
        return readings
    }

    /// The readings of the path's state.
    static func pathReadings(_ path: NetworkPathState?) -> MetricReadings {
        guard let path else {
            return [
                MetricID(NetworkMetrics.connectivity): .unknown(.notReported),
                MetricID(NetworkMetrics.expensive): .unknown(.notReported),
                MetricID(NetworkMetrics.constrained): .unknown(.notReported),
            ]
        }
        let isConnected = path.connectivity == .connected
        return [
            MetricID(NetworkMetrics.connectivity): .known(Double(path.connectivity.rawValue)),
            MetricID(NetworkMetrics.expensive): isConnected
                ? .known(Double(NetworkPathFlag(path.isExpensive).rawValue)) : .unknown(.notReported),
            MetricID(NetworkMetrics.constrained): isConnected
                ? .known(Double(NetworkPathFlag(path.isConstrained).rawValue)) : .unknown(.notReported),
        ]
    }

    /// The interfaces with the first of any repeated name, in order. The system does not repeat a name; if it ever
    /// did, the readings would still have one value for each metric.
    private static func unique(_ interfaces: [NetworkInterfaceCounters]) -> [NetworkInterfaceCounters] {
        var seen: Set<ObservedString> = []
        return interfaces.filter { seen.insert($0.name).inserted }
    }

    /// The change per second of a counter, or unknown when there is no earlier value, no time to divide by, or the
    /// counter went backwards (the interface was reset).
    private static func rate(from earlier: UInt64?, to now: UInt64, seconds: Double?) -> Observed<Double> {
        guard let earlier, let seconds, now >= earlier else { return .unknown(.notReported) }
        return .known(Double(now - earlier) / seconds)
    }

    /// The sum of the counted interfaces' counters, or unknown when the counted set is not the previous read's or any
    /// of the counters went backwards since it, so that the total never jumps (docs/engineering/vitals/README.md
    /// rule 7).
    private static func sum(
        _ members: [NetworkInterfaceCounters],
        _ counter: KeyPath<NetworkInterfaceCounters, UInt64>,
        sameSet: Bool,
        before: [ObservedString: NetworkInterfaceCounters]
    ) -> Observed<Double> {
        guard sameSet else { return .unknown(.notReported) }
        var sum = 0.0
        for member in members {
            guard let earlier = before[member.name], member[keyPath: counter] >= earlier[keyPath: counter] else {
                return .unknown(.notReported)
            }
            sum += Double(member[keyPath: counter])
        }
        return .known(sum)
    }

    /// The sum of the counted interfaces' rates, or unknown when the counted set changed or any rate is unknown.
    private static func total(_ rates: [Observed<Double>?], _ sameSet: Bool) -> Observed<Double> {
        guard sameSet else { return .unknown(.notReported) }
        var sum = 0.0
        for rate in rates {
            guard case let .known(value) = rate else { return .unknown(.notReported) }
            sum += value
        }
        return .known(sum)
    }
}
