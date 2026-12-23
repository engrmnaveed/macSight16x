// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// Sensors that go silent, come back, are listed anew or are let go: which the temperature source counts on, when a
/// part is unknown, and when the source asks to look again. The three sensors named `PMU tdie14` are the hottest.
@Suite(.timeLimit(.minutes(10)))
struct CountedSensorsTests {
    typealias Source = TemperatureSourceTests

    static func sample(_ source: TemperatureSource) async throws -> MetricReadings {
        try await source.sample(context: Source.context)
    }

    /// Reads this many times and answers every request the source asks for. Gives the reads that led to one, counted
    /// from 1, and the last readings.
    static func read(
        _ source: TemperatureSource, times: Int, on line: SourceRequestLine
    ) async throws -> (asks: [Int], last: MetricReadings) {
        var asks: [Int] = []
        var last: MetricReadings = [:]
        for read in 1 ... times {
            last = try await sample(source)
            if line.take().capabilitiesChanged == [TemperatureMetric.source] {
                asks.append(read)
                _ = await source.capabilities()
            }
        }
        return (asks, last)
    }

    // MARK: - A sensor that has answered

    @Test func `a silent sensor that has answered hides its part until it is back, however often the source looks`(
    ) async throws {
        let sensors = ScriptedSensors(TemperatureFixtures.all)
        let (source, line) = await Source.connected(sensors)
        _ = await source.capabilities()
        #expect(try await Self.sample(source) == Source.readings)

        sensors.set("PMU tdie14", to: nil)
        let silent = try await Self.read(source, times: 100, on: line)
        // Asked about at once, then about once a minute.
        #expect(silent.asks == [1, 31, 61, 91])
        #expect(silent.last[Source.hottest] == .unknown(.notReported))
        #expect(silent.last[Source.average] == .unknown(.notReported))
        #expect(silent.last[Source.battery] == .known(26))

        sensors.set("PMU tdie14", to: 95)
        #expect(try await Self.sample(source)[Source.hottest] == .known(95))
        #expect(try await Self.sample(source)[Source.average] == .known(49.5))
    }

    @Test func `a part that goes silent is asked about at once, then about once a minute, and stays covered`(
    ) async throws {
        let sensors = ScriptedSensors(TemperatureFixtures.all)
        let (source, line) = await Source.connected(sensors)
        _ = await source.capabilities()
        #expect(try await Self.sample(source) == Source.readings)
        #expect(line.take().isEmpty)

        // The battery's sensors stay listed under their names and give nothing.
        sensors.set("gas gauge battery", to: nil)
        let silent = try await Self.read(source, times: 61, on: line)
        #expect(silent.asks == [1, 31, 61])
        #expect(silent.last[Source.battery] == .unknown(.notReported))
        #expect(await source.capabilities() == Source.every)

        sensors.set("gas gauge battery", to: 27)
        #expect(try await Self.sample(source)[Source.battery] == .known(27))
        #expect(line.take().isEmpty)
    }

    @Test func `a sensor that comes and goes with every read is asked about once a minute`() async throws {
        let sensors = ScriptedSensors(TemperatureFixtures.all)
        let (source, line) = await Source.connected(sensors)
        _ = await source.capabilities()
        var asks = 0
        for read in 0 ..< 120 {
            sensors.set("NAND CH0 temp", to: read.isMultiple(of: 2) ? nil : 31)
            _ = try await Self.sample(source)
            asks += line.take().isEmpty ? 0 : 1
        }
        #expect(asks == 4)
    }

    // MARK: - A sensor that has not

    @Test func `a sensor silent from the start is left out, looked for once a minute, and counted once it answers`(
    ) async throws {
        let sensors = ScriptedSensors(TemperatureFixtures.all)
        sensors.set("PMU tdie14", to: nil)
        let (source, line) = await Source.connected(sensors)
        #expect(await source.capabilities() == Source.every)

        // It does not hide its part, for however long it is silent.
        let silent = try await Self.read(source, times: 95, on: line)
        #expect(silent.asks == [30, 60, 90])
        #expect(silent.last[Source.hottest] == .known(52))
        #expect(silent.last[Source.average] == .known(46))

        sensors.set("PMU tdie14", to: 95)
        let back = try await Self.read(source, times: 31, on: line)
        #expect(back.last[Source.hottest] == .known(95))
        // Now that it has answered, the part is unknown without it, and nothing is left out.
        sensors.set("PMU tdie14", to: nil)
        #expect(try await Self.sample(source)[Source.hottest] == .unknown(.notReported))
        sensors.set("PMU tdie14", to: 95)
        _ = await source.capabilities()
        _ = line.take()
        #expect(try await Self.read(source, times: 100, on: line).asks.isEmpty)
    }

    @Test func `one that wakes while another falls silent does not take its place`() async throws {
        let sensors = ScriptedSensors(TemperatureFixtures.all)
        sensors.set("PMU tdie1", to: nil)
        let (source, line) = await Source.connected(sensors)
        _ = await source.capabilities()
        #expect(try await Self.sample(source)[Source.hottest] == .known(53))

        // As many answer as before, and the hottest is not among them.
        sensors.set("PMU tdie1", to: 40)
        sensors.set("PMU tdie14", to: nil)
        let swapped = try await Self.read(source, times: 100, on: line)
        #expect(swapped.last[Source.hottest] == .unknown(.notReported))
        sensors.set("PMU tdie14", to: 95)
        #expect(try await Self.sample(source)[Source.hottest] == .known(95))
    }

    @Test func `nor does one that wakes during the look the silence led to`() async throws {
        let sensors = ScriptedSensors(TemperatureFixtures.all)
        sensors.set("PMU tdie1", to: nil)
        // They wake when the sensors are listed for the second time.
        let find: HIDEventSystem.Finder = { matching in
            if !sensors.asked.matching.isEmpty {
                sensors.set("PMU tdie1", to: 40)
            }
            return sensors.find(matching)
        }
        let source = TemperatureSource(find: find)
        let line = SourceRequestLine()
        await source.connect(SourceRequests(of: TemperatureMetric.source, on: line))
        _ = await source.capabilities()
        #expect(try await Self.sample(source)[Source.hottest] == .known(53))

        sensors.set("PMU tdie14", to: nil)
        #expect(try await Self.read(source, times: 1, on: line).asks == [1])
        #expect(try await Self.sample(source)[Source.hottest] == .unknown(.notReported))
        // It is shown again with the first read after it is back.
        sensors.set("PMU tdie14", to: 95)
        #expect(try await Self.sample(source)[Source.hottest] == .known(95))
        #expect(try await Self.sample(source)[Source.average] == .known(49.5))
    }

    @Test func `nor does one that wakes while nobody looks`() async throws {
        let sensors = ScriptedSensors(TemperatureFixtures.all)
        sensors.set("PMU tdie1", to: nil)
        let (source, line) = await Source.connected(sensors)
        _ = await source.capabilities()
        await source.letGo()

        sensors.set("PMU tdie1", to: 40)
        sensors.set("PMU tdie14", to: nil)
        #expect(await source.capabilities() == Source.every)
        let swapped = try await Self.read(source, times: 40, on: line)
        #expect(swapped.last[Source.hottest] == .unknown(.notReported))
        #expect(swapped.last[Source.average] == .unknown(.notReported))
        sensors.set("PMU tdie14", to: 95)
        #expect(try await Self.sample(source)[Source.hottest] == .known(95))
    }

    @Test func `a sensor without an identifier is passed over`() async throws {
        let sensors = ScriptedSensors(TemperatureFixtures.all)
        sensors.change { $0.isIdentified = $0.name != "NAND CH0 temp" }
        let (source, _) = await Source.connected(sensors)
        #expect(await source.capabilities().coverage[TemperatureMetric.ssd] == nil)
        #expect(!sensors.asked.values.map(\.sensor).contains("NAND CH0 temp"))
        #expect(try await Self.sample(source)[Source.hottest] == .known(53))
    }

    // MARK: - Sensors listed anew

    @Test func `sensors listed anew are found by the next request, in the same run, and counted once`() async throws {
        let sensors = ScriptedSensors(TemperatureFixtures.all)
        let (source, line) = await Source.connected(sensors)
        _ = await source.capabilities()

        // Their driver goes, and a request at that moment finds nothing: the last answer stands.
        sensors.replace(with: [])
        await #expect(throws: SampleFailure.readFailed) { try await Self.sample(source) }
        #expect(line.take().capabilitiesChanged == [TemperatureMetric.source])
        #expect(await source.capabilities() == Source.every)
        await #expect(throws: SampleFailure.readFailed) { try await Self.sample(source) }

        // One of them is late: until it answers, the part is as unknown as before.
        sensors.replace(with: TemperatureFixtures.all)
        sensors.set("PMU tdie14", to: nil)
        #expect(await source.capabilities() == Source.every)
        #expect(try await Self.sample(source) == [
            Source.hottestOfAll: .unknown(.notReported),
            Source.hottest: .unknown(.notReported), Source.average: .unknown(.notReported),
            Source.battery: .known(26), Source.ssd: .known(31),
        ])
        sensors.set("PMU tdie14", to: 53)
        #expect(await source.capabilities() == Source.every)
        let before = sensors.asked.values.count
        #expect(try await Self.sample(source) == Source.readings)
        #expect(sensors.asked.values.count == before + 49)
    }

    @Test func `a new run decides afresh`() async {
        let sensors = ScriptedSensors(TemperatureFixtures.all)
        let (source, _) = await Source.connected(sensors)
        #expect(await source.capabilities() == Source.every)
        sensors.replace(with: TemperatureFixtures.ssd)
        #expect(await source.capabilities() == Source.every)

        await source.connect(SourceRequests(of: TemperatureMetric.source, on: SourceRequestLine()))
        #expect(await source.capabilities().coverage == Source.ssdAlone)
        sensors.replace(with: [])
        await source.connect(SourceRequests(of: TemperatureMetric.source, on: SourceRequestLine()))
        #expect(await source.capabilities() == .unavailable(.interfaceMissing))
    }

    // MARK: - Letting go

    @Test func `letting go drops every service, and the next request finds them anew`() async throws {
        let sensors = ScriptedSensors(TemperatureFixtures.all)
        let reader = OffPoolReader(label: "test")
        let source = TemperatureSource(find: sensors.find, reads: reader)
        _ = await source.capabilities()
        // Of all the services listed, only the sensors with known names are kept, once the reader is done with them.
        await reader.drained()
        #expect(sensors.held == 49)

        await source.letGo()
        #expect(sensors.held == 0)
        let asked = sensors.asked.values.count
        await #expect(throws: SampleFailure.readFailed) { try await Self.sample(source) }
        #expect(sensors.asked.values.count == asked)

        #expect(await source.capabilities() == Source.every)
        #expect(try await Self.sample(source) == Source.readings)
        await reader.drained()
        #expect(sensors.held == 49)
    }

    @Test func `a sensor that had answered before the source let go is still missed after it`() async throws {
        let sensors = ScriptedSensors(TemperatureFixtures.all)
        let (source, line) = await Source.connected(sensors)
        _ = await source.capabilities()
        await source.letGo()

        sensors.set("PMU tdie14", to: nil)
        #expect(await source.capabilities() == Source.every)
        #expect(try await Self.read(source, times: 40, on: line).last[Source.hottest] == .unknown(.notReported))
        sensors.set("PMU tdie14", to: 95)
        #expect(try await Self.read(source, times: 31, on: line).last[Source.hottest] == .known(95))
    }

    @Test func `a look that ends after the source was told to let go is not kept`() async {
        let sensors = ScriptedSensors(TemperatureFixtures.all)
        let stuck = StuckRead()
        let find: HIDEventSystem.Finder = { matching in
            stuck.block()
            return sensors.find(matching)
        }
        let reader = OffPoolReader(label: "test")
        let source = TemperatureSource(find: find, reads: reader)
        let request = BackgroundCall { _ = await source.capabilities() }
        await stuck.untilStarted()
        await source.letGo()
        stuck.release()
        await request.wait()
        await reader.drained()
        #expect(sensors.asked.matching.count == 1)
        #expect(sensors.held == 0)
    }
}
