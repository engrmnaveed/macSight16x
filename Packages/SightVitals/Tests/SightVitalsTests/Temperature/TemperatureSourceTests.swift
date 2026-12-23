// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// The temperature source on made-up sensors. The first test is the rule the project set for this interface
/// (docs/decisions.md #42 B and E): any service, property, kind of event or sensor name but the allowed ones, at any
/// point of the source's life, fails it.
@Suite(.timeLimit(.minutes(1)))
struct TemperatureSourceTests {
    static let die = MetricID(TemperatureMetric.die)
    static let average = MetricID(TemperatureMetric.dieAverage)
    static let battery = MetricID(TemperatureMetric.battery)
    static let ssd = MetricID(TemperatureMetric.ssd)
    static let context = SampleContext(time: .now, sincePrevious: nil, isContinuous: false)
    static let every = SourceCapabilities(
        coverage: [
            TemperatureMetric.die: .exact, TemperatureMetric.dieAverage: .exact,
            TemperatureMetric.battery: .exact, TemperatureMetric.ssd: .exact,
        ],
        rule: TemperatureSource.rule
    )
    static let readings: MetricReadings = [
        die: .known(53), average: .known(46.5), battery: .known(26), ssd: .known(31),
    ]

    /// Every name a value may be asked of on the made-up Mac, written out: not worked out from the source's own table.
    static let allowedNames: Set<String?> = [
        "PMU tdie1", "PMU tdie2", "PMU tdie3", "PMU tdie4", "PMU tdie5", "PMU tdie6", "PMU tdie7", "PMU tdie8",
        "PMU tdie9", "PMU tdie10", "PMU tdie11", "PMU tdie12", "PMU tdie13", "PMU tdie14",
        "gas gauge battery", "NAND CH0 temp",
    ]

    @Test func `over its whole life, whatever it finds, the source asks for names and the allowed temperatures only`(
    ) async throws {
        let sensors = ScriptedSensors(TemperatureFixtures.all)
        let source = TemperatureSource(find: sensors.find)
        // First one run through every state, so that each comes as a change; then a new run for each.
        #expect(TemperatureFixtures.everyState.count == 218)
        for isNewRunForEach in [false, true] {
            await source.connect(SourceRequests(of: TemperatureMetric.source, on: SourceRequestLine()))
            for state in TemperatureFixtures.everyState + [TemperatureFixtures.all] {
                if isNewRunForEach {
                    await source.connect(SourceRequests(of: TemperatureMetric.source, on: SourceRequestLine()))
                }
                sensors.replace(with: state)
                _ = try? await source.sample(context: Self.context)
                _ = await source.capabilities()
                _ = try? await source.sample(context: Self.context)
                _ = try await source.readFacts()
            }
        }

        let asked = sensors.asked
        #expect(Set(asked.matching) == [["PrimaryUsagePage": 0xFF00, "PrimaryUsage": 5]])
        #expect(Set(asked.properties) == ["Product"])
        #expect(Set(asked.values.map(\.sensor)) == Self.allowedNames)
        #expect(Set(asked.values.map(\.eventType)) == [15])
        #expect(Set(asked.values.map(\.field)) == [983_040])
        // Asked for nothing else, the source still gives every figure.
        #expect(try await source.sample(context: Self.context) == Self.readings)
    }

    @Test func `names start with the source's identifier`() {
        #expect(TemperatureMetric.source.text == "temperature")
        #expect(Self.every.coverage.keys.map(\.text).sorted() == [
            "temperature.battery", "temperature.die", "temperature.die.average", "temperature.ssd",
        ])
    }

    // MARK: - Which sensors

    @Test(arguments: [
        "PMU tdie", "PMU tdie ", "PMU tdie1 ", "PMU tdie-1", "PMU tdie1a", "PMU tdie1000", "PMU tdie١", "pmu tdie1",
        "PMU2 tdie1", " PMU tdie1", "PMU tdev1", "PMU tcal", "gas gauge battery 2", "Gas gauge battery", "battery",
        "NAND CH1 temp", "NAND CH0 temp ", "NAND", "",
    ])
    func `a sensor whose name was not recorded belongs to no part`(name: String) {
        #expect(TemperaturePart(sensorNamed: name) == nil)
    }

    @Test func `a sensor whose name was recorded belongs to one part`() {
        #expect(TemperaturePart(sensorNamed: "PMU tdie1") == .die)
        #expect(TemperaturePart(sensorNamed: "PMU tdie14") == .die)
        #expect(TemperaturePart(sensorNamed: "gas gauge battery") == .battery)
        #expect(TemperaturePart(sensorNamed: "NAND CH0 temp") == .ssd)
    }

    // MARK: - Values

    /// A part's sensor and metric, with the lowest and the highest temperature it is believed at, written out.
    struct Believed {
        let sensor: String
        let metric: MetricID
        let range: ClosedRange<Double>
    }

    static let believed = [
        Believed(sensor: "PMU tdie1", metric: die, range: -20 ... 130),
        Believed(sensor: "gas gauge battery", metric: battery, range: -20 ... 80),
        Believed(sensor: "NAND CH0 temp", metric: ssd, range: -20 ... 100),
    ]

    @Test(arguments: believed)
    func `a temperature its part can have is given as it is`(part: Believed) async throws {
        for celsius in [part.range.lowerBound, -0.5, 0.5, 45.25, part.range.upperBound] {
            let source = TemperatureSource(find: ScriptedSensors([MadeUpSensor(part.sensor, celsius)]).find)
            #expect(await source.capabilities().isAvailable)
            #expect(try await source.sample(context: Self.context)[part.metric] == .known(celsius))
        }
    }

    @Test(arguments: believed)
    func `a figure its part cannot have is not a temperature, and is never cut to fit`(part: Believed) async throws {
        let beyond = [part.range.lowerBound - 0.01, part.range.upperBound + 0.01]
        for celsius in beyond + [0, -9000, 298.15, 4500, .infinity, -.infinity, .nan] {
            // A sensor that has never given a temperature is not counted on.
            let sensors = ScriptedSensors([MadeUpSensor(part.sensor, celsius)])
            let source = TemperatureSource(find: sensors.find)
            #expect(await source.capabilities() == .unavailable(.interfaceMissing))

            // One that has makes its part unknown, in a read that gives another part's temperature.
            let other = part.sensor == "NAND CH0 temp" ? "gas gauge battery" : "NAND CH0 temp"
            sensors.replace(with: [MadeUpSensor(part.sensor, 30), MadeUpSensor(other, 31)])
            #expect(await source.capabilities().isAvailable)
            sensors.change { $0.celsius = $0.name == part.sensor ? celsius : 31 }
            let readings = try await source.sample(context: Self.context)
            #expect(readings[part.metric] == .unknown(.notReported))
            #expect(readings.values.contains(.known(31)))
        }
    }

    @Test func `one silent sensor makes the whole of its part unknown, and no other`() async throws {
        let sensors = ScriptedSensors(TemperatureFixtures.all)
        let source = TemperatureSource(find: sensors.find)
        _ = await source.capabilities()
        sensors.change { sensor in
            if sensor.name == "PMU tdie3" {
                sensor.celsius = nil
            }
        }
        let readings = try await source.sample(context: Self.context)
        #expect(readings == [
            Self.die: .unknown(.notReported), Self.average: .unknown(.notReported),
            Self.battery: .known(26), Self.ssd: .known(31),
        ])
        #expect(Self.every.contradictions(in: readings).isEmpty)
    }

    // MARK: - Capabilities

    @Test func `the parts are covered, every two seconds while watched and not read otherwise`() async throws {
        let sensors = ScriptedSensors(TemperatureFixtures.all)
        let source = TemperatureSource(find: sensors.find)
        let capabilities = await source.capabilities()
        #expect(capabilities == Self.every)
        #expect(capabilities.rule.whileWatched == .seconds(2))
        #expect(capabilities.rule.otherwise == nil)
        // One look was enough: each of the 49 named sensors was asked once.
        #expect(sensors.asked.matching.count == 1)
        #expect(sensors.asked.values.count == 49)
        #expect(try await source.sample(context: Self.context) == Self.readings)
        #expect(sensors.asked.values.count == 98)
    }

    @Test(arguments: [
        nil, [], TemperatureFixtures.others, TemperatureFixtures.die.map { MadeUpSensor($0.name, -9000) },
        TemperatureFixtures.all.map { MadeUpSensor($0.name, nil) },
    ])
    func `with no list, no known name or no temperature, the interface is missing and a read fails`(
        listed: [MadeUpSensor]?
    ) async {
        let source = TemperatureSource(find: ScriptedSensors(listed).find)
        // Never that the hardware is absent: a refusal would look the same.
        #expect(await source.capabilities() == .unavailable(.interfaceMissing))
        await #expect(throws: SampleFailure.readFailed) {
            try await source.sample(context: Self.context)
        }
    }

    @Test func `a request looks three times before it concludes`() async {
        let none = ScriptedSensors([])
        _ = await TemperatureSource(find: none.find).capabilities()
        #expect(none.asked.matching.count == TemperatureSource.attempts)

        let silent = ScriptedSensors(TemperatureFixtures.ssd.map { MadeUpSensor($0.name, nil) })
        _ = await TemperatureSource(find: silent.find).capabilities()
        // The sensors it has listed are asked again, not listed again.
        #expect(silent.asked.matching.count == 1)
        #expect(silent.asked.values.count == TemperatureSource.attempts)
    }

    @Test func `a sensor that is silent in the first look only is counted on`() {
        let sensors = ScriptedSensors(TemperatureFixtures.battery)
        sensors.change { $0.celsius = $0.celsius == 24.5 ? nil : $0.celsius }
        var look = TemperatureLook().again(sensors.find)
        #expect(look.answering.count == 5 && look.silent.count == 1 && !look.isSettled)
        sensors.change { $0.celsius = 24.5 }
        look = look.again(sensors.find)
        #expect(look.answering.count == 6 && look.silent.isEmpty && look.isSettled)
        // Only the silent one was asked again.
        #expect(sensors.asked.values.count == 7)
    }

    // MARK: - Sensors that come and go

    @Test func `a part that goes silent is asked about at once, then about once a minute, and stays covered`(
    ) async throws {
        let sensors = ScriptedSensors(TemperatureFixtures.all)
        let source = TemperatureSource(find: sensors.find)
        let line = SourceRequestLine()
        await source.connect(SourceRequests(of: TemperatureMetric.source, on: line))
        _ = await source.capabilities()
        #expect(try await source.sample(context: Self.context) == Self.readings)
        #expect(line.take().isEmpty)

        // The battery's sensors stay listed under their names and give nothing.
        sensors.change { $0.celsius = $0.name == "gas gauge battery" ? nil : $0.celsius }
        var asks: [Int] = []
        for read in 1 ... 61 {
            #expect(try await source.sample(context: Self.context)[Self.battery] == .unknown(.notReported))
            if line.take().capabilitiesChanged == [TemperatureMetric.source] {
                asks.append(read)
                #expect(await source.capabilities() == Self.every)
            }
        }
        #expect(asks == [1, 31, 61])

        sensors.change { $0.celsius = $0.name == "gas gauge battery" ? 27 : $0.celsius }
        #expect(try await source.sample(context: Self.context)[Self.battery] == .known(27))
        #expect(line.take().isEmpty)
    }

    @Test func `sensors listed anew are found by the next request, in the same run`() async throws {
        let sensors = ScriptedSensors(TemperatureFixtures.all)
        let source = TemperatureSource(find: sensors.find)
        let line = SourceRequestLine()
        await source.connect(SourceRequests(of: TemperatureMetric.source, on: line))
        _ = await source.capabilities()

        // Their driver goes, and a request at that moment finds nothing: the last answer stands.
        sensors.replace(with: [])
        await #expect(throws: SampleFailure.readFailed) { try await source.sample(context: Self.context) }
        #expect(line.take().capabilitiesChanged == [TemperatureMetric.source])
        #expect(await source.capabilities() == Self.every)
        await #expect(throws: SampleFailure.readFailed) { try await source.sample(context: Self.context) }

        sensors.replace(with: TemperatureFixtures.all)
        #expect(await source.capabilities() == Self.every)
        #expect(try await source.sample(context: Self.context) == Self.readings)
    }

    @Test func `a new run decides afresh`() async {
        let sensors = ScriptedSensors(TemperatureFixtures.all)
        let source = TemperatureSource(find: sensors.find)
        await source.connect(SourceRequests(of: TemperatureMetric.source, on: SourceRequestLine()))
        #expect(await source.capabilities() == Self.every)
        sensors.replace(with: TemperatureFixtures.ssd)
        #expect(await source.capabilities() == Self.every)

        await source.connect(SourceRequests(of: TemperatureMetric.source, on: SourceRequestLine()))
        #expect(await source.capabilities().coverage == [TemperatureMetric.ssd: .exact])
        sensors.replace(with: [])
        await source.connect(SourceRequests(of: TemperatureMetric.source, on: SourceRequestLine()))
        #expect(await source.capabilities() == .unavailable(.interfaceMissing))
    }

    // MARK: - Requests that cannot look

    @Test func `a cancelled request concludes nothing, and the next read asks again`() async {
        let sensors = ScriptedSensors(TemperatureFixtures.all)
        let source = TemperatureSource(find: sensors.find)
        let line = SourceRequestLine()
        await source.connect(SourceRequests(of: TemperatureMetric.source, on: line))
        let first = await inCancelledTask { await source.capabilities() }
        #expect(first == SourceCapabilities(coverage: [:], rule: TemperatureSource.rule))
        #expect(sensors.asked.matching.isEmpty)
        await #expect(throws: SampleFailure.readFailed) { try await source.sample(context: Self.context) }
        #expect(line.take().capabilitiesChanged == [TemperatureMetric.source])

        #expect(await source.capabilities() == Self.every)
        #expect(await inCancelledTask { await source.capabilities() } == Self.every)
    }

    @Test func `behind a stuck read, a request repeats the last answer`() async {
        let sensors = ScriptedSensors(TemperatureFixtures.all)
        let reader = OffPoolReader(label: "test", patience: .seconds(3600))
        let source = TemperatureSource(find: sensors.find, reads: reader)
        #expect(await source.capabilities() == Self.every)

        let stuck = StuckRead()
        let held = BackgroundCall { _ = try? await reader.run { () throws(SampleFailure) in stuck.block() } }
        await stuck.untilStarted()
        reader.expireCurrentRead()
        #expect(await source.capabilities() == Self.every)
        await #expect(throws: SampleFailure.readFailed) { try await source.sample(context: Self.context) }

        stuck.release()
        await held.wait()
        await #expect(throws: Never.self) { try await source.sample(context: Self.context) }
    }
}
