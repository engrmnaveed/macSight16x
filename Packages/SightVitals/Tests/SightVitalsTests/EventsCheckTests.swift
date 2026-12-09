// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Testing

/// A check for a person on the test Mac: does a change of network or a volume mounted or ejected reach the sampler
/// within a second, through the path monitor and DiskArbitration? It needs someone to turn Wi-Fi off and on, plug a
/// cable, mount and eject disk images while it runs, so it runs only when asked for
/// (docs/engineering/vitals/README.md, "To verify"):
///
///     SIGHT_MEASURE=events-check swift test --package-path Packages/SightVitals --filter EventsCheckTests
///
/// `SIGHT_MEASURE_SECONDS` sets how long it runs (180 by default). It prints one line for each read and each change
/// of facts of the `network` and `disk.space` sources: the second since the start, the source, and how many
/// interfaces or volumes it holds. It prints no name and no address.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "events-check"))
struct EventsCheckTests {
    @Test func `each network and disk space read is printed while a person changes the network and the volumes`(
    ) async throws {
        let seconds = ProcessInfo.processInfo.environment["SIGHT_MEASURE_SECONDS"].flatMap(Int.init) ?? 180
        let sampler = VitalsSampler(sources: [NetworkSource(), DiskSpaceSource()])
        let updates = await sampler.updates()
        let start = ContinuousClock.now
        let run = Task { await sampler.run() }
        print("Nobody is watching: network is read every 5 s and disk space every 60 s on their own slots.")
        print("Turn Wi-Fi off and on, plug and unplug a cable, connect a VPN; mount, rename and eject a disk image.")
        print("Each change should show as a read within about a second, between the slots.")
        let printer = Task {
            for await update in updates {
                let second = start.duration(to: .now) / .seconds(1)
                switch update {
                case let .sampled(sample):
                    let instances = Set(sample.readings.keys.compactMap(\.instance)).count
                    print(String(format: "%7.1f s  %@  read, %d instances", second, sample.source.text, instances))
                case let .factsChanged(source):
                    let count = await Self.factsCount(of: source, in: sampler)
                    print(String(format: "%7.1f s  %@  facts changed, %@", second, source.text, count))
                default:
                    continue
                }
            }
        }
        try await Task.sleep(for: .seconds(seconds))
        run.cancel()
        await run.value
        printer.cancel()
    }

    /// How many interfaces or volumes the facts list, as text.
    static func factsCount(of source: MetricSourceID, in sampler: VitalsSampler<ContinuousClock>) async -> String {
        if source == NetworkMetrics.source, case let .known(facts) = await sampler.facts(NetworkFacts.self) {
            return "\(facts.interfaces.count) interfaces"
        }
        if source == DiskSpaceMetrics.source, case let .known(facts) = await sampler.facts(DiskSpaceFacts.self) {
            return "\(facts.volumes.count) volumes"
        }
        return "none"
    }
}
