// SPDX-License-Identifier: Apache-2.0

import SightVitals

extension SampleVitals {
    /// How busy the GPU is, in whole percents, as its driver reports it: 12% at now (the guide). The hour before is
    /// made up: a little work all the time, and more while its person scrolls through the install's output.
    static let gpuUsage = VitalsCurve(
        seed: 701, ripple: .relative(0.15), bounds: 0 ... 1, step: .parts(100), shape: SampleHistory.load, [
            (at(9, 2), 0.1), (at(9, 14), 0.1), (at(9, 15), 0.16), (at(9, 18), 0.11), (at(9, 44), 0.1),
            (at(9, 45), 0.18), (at(9, 47), 0.1), (at(10, 1), 0.11), (now, 0.12),
        ]
    )

    /// The memory the GPU is using, in whole pages. Made up, as no screen shows it: a part of the memory in use.
    static let gpuMemory = VitalsCurve(
        seed: 702, ripple: .absolute(12e6), step: .multiple(page), [
            (at(9, 2), 1.12e9), (at(9, 45), 1.21e9), (now, 1.18e9),
        ]
    )

    /// The GPU source, whose driver gives both of its figures.
    static func gpu() -> DemoSourceVitals {
        DemoSourceVitals(
            id: GPUMetric.source,
            capabilities: SourceCapabilities(coverage: exact([GPUMetric.usage, GPUMetric.memoryUsed])),
            facts: nil,
            series: [
                DemoSeries(GPUMetric.usage, curve: gpuUsage),
                DemoSeries(GPUMetric.memoryUsed, curve: gpuMemory),
            ]
        )
    }
}
