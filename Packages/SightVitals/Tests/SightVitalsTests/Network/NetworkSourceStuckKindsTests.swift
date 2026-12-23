// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// The network source when System Configuration does not answer: its requests go through an off-pool reader, as in
/// the app, and the test holds the call with a gate, never with a clock.
@Suite(.timeLimit(.minutes(10)))
struct NetworkSourceStuckKindsTests {
    typealias Readers = NetworkSourceReadersTests
    typealias Fixture = NetworkFixtures

    /// A read one second of sampling short of the limit for a request, counted from a request made at the first read.
    static let shortOfLimit = Readers.after(NetworkSource.kindsPatience.components.seconds - 1)

    /// A source whose requests to System Configuration run on `reader`. The first call blocks until `stuck` is
    /// released; every call that returns names en0 as Wi-Fi and en7 as wired.
    static func source(_ stuck: StuckRead, on reader: OffPoolReader) -> NetworkSource {
        var readers = StandInNetworkReaders(Readers.interfaces).readers
        readers.kinds = {
            await NetworkKindReader.read(on: reader) {
                if stuck.begun == 0 {
                    stuck.block()
                }
                return Readers.wifiAndWired
            }
        }
        return NetworkSource(readers: readers)
    }

    @Test func `a request System Configuration never answers is given up, and asked again when the call returns`(
    ) async throws {
        let stuck = StuckRead()
        // No patience: while the first call is stuck, every later request is refused at once.
        let reader = OffPoolReader(label: "test", patience: .zero)
        let source = Self.source(stuck, on: reader)

        _ = try await Readers.sample(source, Readers.first)
        await stuck.untilStarted()

        // Short of the limit the source goes on waiting, and every read goes on working without the totals.
        let waiting = try await Readers.sample(source, Self.shortOfLimit)
        #expect(waiting[Fixture.id(NetworkMetrics.interfaceReceived, "en0")] == .known(1000))
        #expect(Readers.totals(waiting) == Readers.unknownTotals)
        #expect(await source.isAskingForKinds)

        // At the limit the request is given up: it ends with no answer, though its call is still stuck.
        _ = try await Readers.sample(source, Readers.after(1))
        await source.waitForKinds()
        #expect(await !source.isAskingForKinds)

        // The next reads ask again. The stuck call still holds the reader, so each request fails at once, and its
        // call never runs.
        for _ in 0 ..< 3 {
            let refused = try await Readers.sample(source, Readers.after(1))
            #expect(Readers.totals(refused) == Readers.unknownTotals)
            await source.waitForKinds()
            #expect(await !source.isAskingForKinds)
        }
        #expect(stuck.begun == 1)
        #expect(reader.waitingCallers == 0)

        // Once the call returns, the next request is answered, and the totals follow as after any answer.
        stuck.release()
        await reader.drained()
        _ = try await Readers.sample(source, Readers.after(1))
        await source.waitForKinds()
        #expect(try await Readers.totals(Readers.sample(source, Readers.after(1))) == Readers.unknownTotals)
        #expect(try await Readers.totals(Readers.sample(source, Readers.after(1))) == [
            .known(1500),
            .known(500),
            .known(0),
            .known(0),
        ])
    }

    @Test func `a request that is only slow is not given up before the limit, and its answer is kept`() async throws {
        let stuck = StuckRead()
        let reader = OffPoolReader(label: "test", patience: .zero)
        let source = Self.source(stuck, on: reader)

        _ = try await Readers.sample(source, Readers.first)
        await stuck.untilStarted()
        _ = try await Readers.sample(source, Self.shortOfLimit)
        #expect(await source.isAskingForKinds)

        stuck.release()
        await source.waitForKinds()
        _ = try await Readers.sample(source, Readers.after(1))
        let answered = try await Readers.sample(source, Readers.after(1))
        #expect(answered[Fixture.id(NetworkMetrics.received)] == .known(1500))
        #expect(stuck.begun == 1)
    }

    @Test func `time while the sampler was stopped does not count toward the limit`() async throws {
        let stuck = StuckRead()
        let reader = OffPoolReader(label: "test", patience: .zero)
        let source = Self.source(stuck, on: reader)

        _ = try await Readers.sample(source, Readers.first)
        await stuck.untilStarted()
        // A new run's first read has no previous read: the request under way stays, however long the stop was.
        _ = try await Readers.sample(source, Readers.first)
        #expect(await source.isAskingForKinds)

        stuck.release()
        await source.waitForKinds()
        #expect(stuck.begun == 1)
    }
}
