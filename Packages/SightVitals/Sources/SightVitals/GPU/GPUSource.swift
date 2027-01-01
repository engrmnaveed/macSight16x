// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Reads how busy the Mac's GPU is and how much memory it is using, from the statistics its driver publishes in the I/O
/// registry (docs/engineering/vitals/gpu.md).
///
/// The keys are not documented, so a macOS release can take them away: the source is then unavailable, or gives the
/// metric that is left. One read takes a fraction of a millisecond, so it runs where it is called.
public actor GPUSource: MetricSource {
    /// How many times a request looks for the statistics before it concludes this Mac does not publish them.
    static let attempts = 3

    /// The source's identifier.
    public nonisolated let id = GPUMetric.source

    private let find: DeviceRegistry.Finder
    private let pause: Duration
    /// The Mac's memory, in bytes, which the GPU shares.
    private let installedMemory: UInt64
    private var latest = LatestCapabilities()
    /// The way to the sampler for the run in progress, to say when the driver publishes a key it did not before.
    private var requests: SourceRequests?
    /// Whether a request in this run has found the statistics. From then on a request that finds none is, like one
    /// failed read, no proof that they are gone (docs/decisions.md #30 d): the GPU is part of the chip and does not
    /// leave. The last answer stands, and the reads show gaps until the statistics are back or the run ends.
    private var answeredAvailableThisRun = false

    /// Makes a source that reads this Mac's GPU.
    public init() {
        self.init(
            find: { DeviceRegistry.firstEntry(ofClass: $0) },
            pause: .milliseconds(250),
            installedMemory: ProcessInfo.processInfo.physicalMemory
        )
    }

    /// Makes a source that finds registry entries through `find`, waiting `pause` between a request's attempts, on a
    /// Mac with this much memory.
    init(find: @escaping DeviceRegistry.Finder, pause: Duration = .zero, installedMemory: UInt64 = 16 << 30) {
        self.find = find
        self.pause = pause
        self.installedMemory = installedMemory
    }

    /// Keeps the way to say that the GPU's coverage changed. A new run has had no answer yet.
    public func connect(_ requests: SourceRequests) async {
        self.requests = requests
        answeredAvailableThisRun = false
    }

    /// Reports which of the two metrics this Mac's driver publishes, read on the standard rule. Unavailable when
    /// several looks find neither, and no request in this run has found one before.
    public func capabilities() async -> SourceCapabilities {
        let ask = latest.ask()
        for attempt in 1 ... Self.attempts {
            if let statistics = GPUStatistics.read(from: find) {
                let found = SourceCapabilities(coverage: GPUReadings.coverage(of: statistics))
                latest.answer(ask, with: found)
                answeredAvailableThisRun = true
                return found
            }
            if attempt < Self.attempts {
                // A cancelled request does not wait. It still looks as often, and its run is over.
                try? await Task.sleep(for: pause)
            }
        }
        var answer = SourceCapabilities.unavailable(.interfaceMissing)
        if answeredAvailableThisRun, let last = latest.reported {
            answer = last
        }
        latest.answer(ask, with: answer)
        return answer
    }

    /// Reads both metrics once. A read that finds no statistics is one failed read. A key the driver did not publish
    /// when the source reported its coverage is left out, and the source asks to be asked again, so the metric is
    /// covered from the next answer on.
    public func sample(context _: SampleContext) async throws(SampleFailure) -> MetricReadings {
        guard let statistics = GPUStatistics.read(from: find) else { throw .readFailed }
        let shown = GPUReadings.coverage(of: statistics)
        if latest.leavesOut(shown) {
            requests?.capabilitiesChanged()
        }
        return GPUReadings.readings(
            from: statistics,
            coverage: latest.table ?? shown,
            installedMemory: installedMemory
        )
    }

    public func discardAnswer() async {
        latest.forget()
        answeredAvailableThisRun = false
    }
}
