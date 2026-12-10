// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightVitals

extension SampleVitals {
    /// Cores in the M4 Pro the guide names: 12 (A7a), 8 of the higher-performance kind and 4 of the other, as Apple
    /// builds the 12-core chip. The facts say how many of each kind; nothing says which core is which (vitals/cpu.md).
    static let coreCount = 12

    /// How long the Mac has been up at "now": "6 days 4 h" in A7a, which the duration formatter prints "6 days".
    static let uptime: TimeInterval = 6 * 86400 + 4 * 3600

    /// Share of the processor spent in user mode: 17% at now (A7a), so that with the kernel's 6% the total is the
    /// guide's 23%.
    static let cpuUser = VitalsCurve(
        seed: 101, ripple: .absolute(0.025), bounds: 0 ... 0.5, shape: SampleHistory.processor, [
            (at(9, 2), 0.10), (at(9, 11, 50), 0.10), (at(9, 12, 5), 0.24), (at(9, 12, 40), 0.13),
            (at(9, 13, 55), 0.12), (at(9, 14, 10), 0.36), (at(9, 15, 20), 0.34), (at(9, 16), 0.15),
            (at(9, 25, 55), 0.13), (at(9, 26, 2), 0.27), (at(9, 26, 8), 0.14), (at(9, 31), 0.15),
            (at(9, 31, 4), 0.19), (at(9, 31, 10), 0.14), (at(9, 40, 5), 0.14), (at(9, 40, 30), 0.16),
            (at(9, 41), 0.13), (at(9, 57, 55), 0.13), (at(9, 58, 3), 0.20), (at(9, 58, 10), 0.14),
            (at(10, 1, 40), 0.15), (now, 0.17),
        ]
    )

    /// Share of the processor spent in the kernel: 6% at now (A7a).
    static let cpuSystem = VitalsCurve(
        seed: 102, ripple: .absolute(0.008), bounds: 0 ... 0.1, shape: SampleHistory.processor, [
            (at(9, 2), 0.040), (at(9, 12, 5), 0.070), (at(9, 12, 40), 0.045), (at(9, 14, 10), 0.090),
            (at(9, 15, 20), 0.085), (at(9, 16), 0.045), (at(9, 31, 2), 0.060), (at(9, 31, 10), 0.045),
            (at(9, 58, 3), 0.065), (at(9, 58, 10), 0.045), (at(10, 1, 40), 0.050), (now, 0.06),
        ]
    )

    /// Load averages over one, five and fifteen minutes: 2.41, 2.18 and 1.96 at now (the guide and A7a). The longer
    /// the average, the smoother and later it follows the install at 09:14.
    static let loads = [
        VitalsCurve(seed: 111, ripple: .absolute(0.03), shape: SampleHistory.load, [
            (at(9, 2), 1.62), (at(9, 12), 1.70), (at(9, 13), 1.95), (at(9, 14), 1.90), (at(9, 16), 4.60),
            (at(9, 20), 3.20), (at(9, 26), 2.50), (at(9, 27), 2.70), (at(9, 31), 2.30), (at(9, 40), 2.05),
            (at(9, 50), 1.90), (at(9, 58), 2.00), (at(9, 59), 2.35), (now, 2.41),
        ]),
        VitalsCurve(seed: 112, ripple: .absolute(0.008), shape: SampleHistory.load, [
            (at(9, 2), 1.74), (at(9, 14), 1.80), (at(9, 19), 3.15), (at(9, 30), 2.55), (at(9, 45), 2.10),
            (at(9, 55), 2.00), (now, 2.18),
        ]),
        VitalsCurve(seed: 113, ripple: .absolute(0.003), shape: SampleHistory.load, [
            (at(9, 2), 1.81), (at(9, 14), 1.82), (at(9, 24), 2.35), (at(9, 40), 2.20), (at(9, 55), 2.00),
            (now, 1.96),
        ]),
    ]

    /// How much of the work each core takes, before a ripple of its own: four cores take less than the rest.
    static let coreWeights = [0.50, 0.45, 0.40, 0.45, 1.30, 1.25, 1.20, 1.15, 1.10, 1.20, 1.25, 1.15]

    /// Each core's busy time as a multiple of the whole processor's, a number of seconds before now. Their mean is
    /// 1, so the cores' mean is the total.
    static func coreShares(secondsBeforeNow seconds: Int) -> [Double] {
        let weights = coreWeights.enumerated().map { core, weight in
            weight * (1 + 0.15 * (2 * VitalsCurve.noise(seed: 120 + UInt64(core), second: seconds) - 1))
        }
        let total = weights.reduce(0, +)
        return weights.map { $0 * Double(coreWeights.count) / total }
    }

    /// The CPU source: the live source's table on Apple silicon, which has no usage by kind of core.
    static func cpu(now: Date) -> DemoSourceVitals {
        let names = [
            CPUMetric.usage, CPUMetric.user, CPUMetric.system,
            CPUMetric.coreUsage, CPUMetric.coreUser, CPUMetric.coreSystem,
            CPUMetric.loadOneMinute, CPUMetric.loadFiveMinutes, CPUMetric.loadFifteenMinutes,
        ]
        let user = cpuUser
        let system = cpuSystem
        var series = [
            DemoSeries(CPUMetric.usage) { user.value(secondsBeforeNow: $0) + system.value(secondsBeforeNow: $0) },
            DemoSeries(CPUMetric.user, curve: user),
            DemoSeries(CPUMetric.system, curve: system),
        ]
        for core in 0 ..< coreCount {
            let share = { @Sendable (seconds: Int) in coreShares(secondsBeforeNow: seconds)[core] }
            series += [
                DemoSeries(CPUMetric.coreUsage, .index(core)) {
                    (user.value(secondsBeforeNow: $0) + system.value(secondsBeforeNow: $0)) * share($0)
                },
                DemoSeries(CPUMetric.coreUser, .index(core)) { user.value(secondsBeforeNow: $0) * share($0) },
                DemoSeries(CPUMetric.coreSystem, .index(core)) { system.value(secondsBeforeNow: $0) * share($0) },
            ]
        }
        let loadNames = [CPUMetric.loadOneMinute, CPUMetric.loadFiveMinutes, CPUMetric.loadFifteenMinutes]
        series += zip(loadNames, loads).map { DemoSeries($0, curve: $1) }
        return DemoSourceVitals(
            id: CPUFacts.source,
            capabilities: SourceCapabilities(coverage: exact(names)),
            facts: CPUFacts(
                physicalCores: .known(coreCount),
                logicalCores: .known(coreCount),
                levels: .known([
                    CoreLevel(index: 0, physicalCores: .known(8), logicalCores: .known(8)),
                    CoreLevel(index: 1, physicalCores: .known(4), logicalCores: .known(4)),
                ]),
                bootTime: .known(now.addingTimeInterval(-uptime))
            ),
            series: series
        )
    }
}
