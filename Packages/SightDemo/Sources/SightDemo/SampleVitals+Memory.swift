// SPDX-License-Identifier: Apache-2.0

import SightVitals

extension SampleVitals {
    /// The Mac's installed memory: 24 GB (the guide's "This Mac").
    static let installedMemory = 24 * gibibyte

    /// Memory in use: 61% of 24 GB at now (the guide), which the formatter prints "15 GB". It grows as Claude Code
    /// starts and npm installs.
    static let memoryUsed = gibibytes(seed: 201, ripple: 0.02, shape: SampleHistory.memoryInUse, [
        (at(9, 2), 13.20), (at(9, 12), 13.30), (at(9, 12, 30), 13.55), (at(9, 14), 13.60), (at(9, 15), 14.10),
        (at(9, 16), 14.30), (at(9, 20), 14.00), (at(9, 26), 14.20), (at(9, 40), 14.40), (at(9, 58), 14.50),
        (now, 0.61 * 24),
    ])

    /// Free memory, made up: about 1 GB.
    static let memoryFree = gibibytes(seed: 206, ripple: 0.03, shape: SampleHistory.memoryFree, [
        (at(9, 2), 1.50), (at(9, 14), 1.00), (now, 1.10),
    ])

    /// Purgeable memory, made up: 0.3 to 0.6% of installed memory, as vitals/memory.md measured on a live Mac (§3.1),
    /// which is 0.07 to 0.14 GB of 24 GB. The anchors and the ripple keep every second inside that.
    static let memoryPurgeable = gibibytes(seed: 207, ripple: 0.008, [(at(9, 2), 0.09), (at(9, 15), 0.12), (now, 0.10)])

    /// App memory, wired memory and compressed memory: 9.8, 3.1 and 1.7 GB at now (A7b), and free memory.
    static let memoryParts = [
        (MemoryMetric.app, gibibytes(seed: 202, ripple: 0.015, shape: SampleHistory.memoryInUse, [
            (at(9, 2), 8.30), (at(9, 12, 30), 8.60), (at(9, 15), 9.00), (at(9, 40), 9.50), (now, 9.8),
        ])),
        (MemoryMetric.wired, gibibytes(seed: 203, ripple: 0.002, [(at(9, 2), 3.00), (at(9, 15), 3.05), (now, 3.1)])),
        (MemoryMetric.compressed, gibibytes(seed: 204, ripple: 0.005, shape: SampleHistory.memoryCompressed, [
            (at(9, 2), 1.40), (at(9, 30), 1.60), (now, 1.7),
        ])),
        (MemoryMetric.free, memoryFree),
    ]

    /// Cached files, as the live source's figures relate (vitals/memory.md §3): used, free and cached memory together
    /// are the installed memory plus the purgeable pages, which are counted in both used and cached. So cached
    /// memory is what is left of that sum once used and free memory are taken, at every second. It is about 8 GB at
    /// now, and a whole number of pages like the figures it is worked out from.
    static func memoryCached(secondsBeforeNow seconds: Int) -> Double {
        installedMemory + memoryPurgeable.value(secondsBeforeNow: seconds)
            - memoryUsed.value(secondsBeforeNow: seconds) - memoryFree.value(secondsBeforeNow: seconds)
    }

    /// A curve of whole pages, from anchors and a ripple in gibibytes.
    static func gibibytes(
        seed: UInt64,
        ripple: Double,
        shape: HistoryShape? = nil,
        _ anchors: [(Int, Double)]
    ) -> VitalsCurve {
        VitalsCurve(
            seed: seed,
            ripple: .absolute(ripple * gibibyte),
            bounds: 0 ... installedMemory,
            step: .multiple(page),
            shape: shape,
            anchors.map { ($0.0, $0.1 * gibibyte) }
        )
    }

    /// The memory source. Pressure is normal all hour and there is no swap (the guide). The live source knows pressure
    /// only once it has changed since the app started; a pressure that went back to normal reads the same.
    static func memory() -> DemoSourceVitals {
        let used = memoryUsed
        let installed = installedMemory
        let series = [
            DemoSeries(MemoryMetric.used, curve: used),
            DemoSeries(MemoryMetric.usedShare) { used.value(secondsBeforeNow: $0) / installed },
            DemoSeries(MemoryMetric.swapUsed, constant: 0),
            DemoSeries(MemoryMetric.swapTotal, constant: 0),
            DemoSeries(MemoryMetric.pressure, constant: Double(MemoryPressure.normal.rawValue)),
            DemoSeries(MemoryMetric.cached, value: memoryCached),
        ] + memoryParts.map { DemoSeries($0.0, curve: $0.1) }
        return DemoSourceVitals(
            id: MemoryFacts.source,
            capabilities: SourceCapabilities(coverage: exact(MemoryMetric.all)),
            facts: MemoryFacts(physicalMemory: Int64(installedMemory)),
            series: series
        )
    }
}
