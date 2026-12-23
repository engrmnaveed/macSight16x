// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// The fan source on a made-up controller. The first test is the rule the project set for this interface
/// (docs/decisions.md #42 C). A command that is not one of the two that read, or a key that is not an allowed one,
/// fails it, at any point of the source's life.
@Suite(.timeLimit(.minutes(10)))
struct FanSourceTests {
    static let context = SampleContext(time: .now, sincePrevious: nil, isContinuous: false)
    static let covered = SourceCapabilities(coverage: [FanMetric.speed: .exact])

    /// The commands that ask how a key is laid out and for its value. Written out, not taken from the code.
    static let layout: UInt8 = 9
    static let value: UInt8 = 5

    static func speed(_ fan: Int) -> MetricID {
        MetricID(FanMetric.speed, instance: .index(fan))
    }

    static let readings: MetricReadings = [speed(0): .known(2400), speed(1): .known(2600.5)]

    /// The fans the source found on a controller with these keys, and the controller.
    static func found(_ keys: FanFixtures.Keys = FanFixtures.turning) async -> (FanSource, ScriptedController) {
        let controller = ScriptedController(keys)
        let source = FanSource(open: controller.open)
        _ = await source.capabilities()
        return (source, controller)
    }

    static func sample(_ source: FanSource) async throws -> MetricReadings {
        try await source.sample(context: context)
    }

    @Test func `over its whole life, whatever it finds, the source only reads, and only the allowed keys`(
    ) async throws {
        let controller = ScriptedController(FanFixtures.turning)
        let source = FanSource(open: controller.open)
        // First one run through every state, so that each comes as a change; then a new run for each.
        for isNewRunForEach in [false, true] {
            await source.connect(SourceRequests(of: FanMetric.source, on: SourceRequestLine()))
            for state in FanFixtures.everyState + [FanFixtures.turning] {
                if isNewRunForEach {
                    await source.letGo()
                    await source.connect(SourceRequests(of: FanMetric.source, on: SourceRequestLine()))
                }
                controller.replace(with: state)
                _ = try? await Self.sample(source)
                _ = await source.capabilities()
                _ = try? await Self.sample(source)
                _ = try? await source.readFacts()
            }
            // The driver goes away, and comes back.
            for refusal in [SMCFailure.noDriver, .refused(-536_870_207)] {
                controller.refuse(opening: refusal, calls: refusal)
                _ = await source.capabilities()
                _ = try? await Self.sample(source)
                _ = try? await source.readFacts()
                controller.refuse()
                _ = await source.capabilities()
            }
        }

        let asked = controller.asked
        #expect(Set(asked.classes) == ["AppleSMC"])
        #expect(Set(asked.blocks.map(\.command)) == [5, 9])
        // Ten fans at the most, one of the states.
        let digits = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9"]
        let allowed = ["FNum"] + digits.flatMap { ["F\($0)Ac", "F\($0)Mn", "F\($0)Mx"] }
        #expect(Set(asked.blocks.map(\.key)) == Set(allowed))
        // A question says how long the value is, and nothing else is in the block.
        #expect(Set(asked.blocks.filter { $0.command == Self.layout }.map(\.size)) == [0])
        #expect(Set(asked.blocks.filter { $0.command == Self.value && $0.key == "FNum" }.map(\.size)) == [1])
        #expect(Set(asked.blocks.filter { $0.command == Self.value && $0.key != "FNum" }.map(\.size)) == [4])
        #expect(Set(asked.blocks.map(\.rest)) == [[0]])
        // Asked for nothing else, the source still gives every figure.
        #expect(try await Self.sample(source) == Self.readings)
    }

    // MARK: - Which fans

    @Test func `each fan's speed is covered, on the standard rule, and a stopped fan reads zero`() async throws {
        let (source, controller) = await Self.found()
        #expect(await source.capabilities() == Self.covered)
        #expect(!source.isUsedOnlyWhileWatched)
        #expect(try await Self.sample(source) == Self.readings)
        controller.replace(with: FanFixtures.stopped)
        #expect(try await Self.sample(source) == [Self.speed(0): .known(0), Self.speed(1): .known(0)])
        #expect(FanMetric.speed.text.hasPrefix(FanMetric.source.text + "."))
    }

    @Test func `a Mac that says three times that it has no fan has none, and is asked nothing else`() async {
        let (source, controller) = await Self.found(FanFixtures.none.merging(FanFixtures.others) { $1 })
        #expect(controller.asked.keys(Self.value) == ["FNum", "FNum", "FNum"])
        #expect(controller.asked.keys(Self.layout) == ["FNum"])
        #expect(await source.capabilities() == .unavailable(.hardwareAbsent))
        await #expect(throws: SampleFailure.readFailed) { try await Self.sample(source) }
        await #expect(throws: SampleFailure.readFailed) { try await source.readFacts() }
    }

    /// Sent the blocks of a request's looks, the controller says that there is no fan until the given one.
    @Test func `one odd look does not make a Mac one without fans`() async {
        for (after, expected) in [
            (FanFixtures.turning, Self.covered), ([:], SourceCapabilities.unavailable(.interfaceMissing)),
        ] {
            let controller = ScriptedController(FanFixtures.none)
            // The first look asks two questions, how the number is laid out and what it is.
            controller.replace(with: after, afterBlocks: 2)
            #expect(await FanSource(open: controller.open).capabilities() == expected)
        }
    }

    static let noNumber: [ScriptedController.Value?] = [
        nil, .byte(11), .byte(255), .float(2), .odd(type: "ui8 ", bytes: [2, 0]), .cutShort, .refused(1),
    ]

    @Test(arguments: noNumber)
    func `without a number of fans that can be, the interface is missing after three looks`(
        number: ScriptedController.Value?
    ) async {
        let controller = ScriptedController(FanFixtures.turning)
        controller.set("FNum", to: number)
        #expect(await FanSource(open: controller.open).capabilities() == .unavailable(.interfaceMissing))
        #expect(controller.asked.keys(Self.layout).count == FanSource.attempts
            || controller.asked.keys(Self.value).count == FanSource.attempts)
        // No fan was asked about.
        #expect(Set(controller.asked.blocks.map(\.key)) == ["FNum"])
    }

    @Test(arguments: [SMCFailure.noDriver, .refused(-536_870_207)])
    func `a driver that is missing or cannot be opened is a missing interface`(refusal: SMCFailure) async {
        let controller = ScriptedController(FanFixtures.turning)
        controller.refuse(opening: refusal)
        let source = FanSource(open: controller.open)
        // Never that the Mac has no fans.
        #expect(await source.capabilities() == .unavailable(.interfaceMissing))
        #expect(controller.asked.classes.count == FanSource.attempts)
        #expect(controller.asked.blocks.isEmpty)
        controller.refuse()
        #expect(await source.capabilities() == Self.covered)
    }

    @Test func `fans of which none gives a speed are a missing interface, and one that does is enough`() async throws {
        let controller = ScriptedController(FanFixtures.turning)
        controller.set("F0Ac", to: nil)
        controller.set("F1Ac", to: .float(-1))
        let source = FanSource(open: controller.open)
        #expect(await source.capabilities() == .unavailable(.interfaceMissing))

        controller.set("F1Ac", to: .float(2500))
        #expect(await source.capabilities() == Self.covered)
        let readings = try await Self.sample(source)
        #expect(readings == [Self.speed(0): .unknown(.notReported), Self.speed(1): .known(2500)])
        #expect(Self.covered.contradictions(in: readings).isEmpty)
        // It is there from the read in which it first answers.
        controller.set("F0Ac", to: .float(2400))
        #expect(try await Self.sample(source)[Self.speed(0)] == .known(2400))
    }

    // MARK: - Figures

    @Test(arguments: [0, 0.5, 2317.25, 10000])
    func `a speed a fan can have is given as it is`(speed: Float) async throws {
        let (source, controller) = await Self.found()
        controller.set("F0Ac", to: .float(speed))
        #expect(try await Self.sample(source)[Self.speed(0)] == .known(Double(speed)))
    }

    @Test(arguments: [-0.5, 10000.5, 40000, -.infinity, .infinity, .nan] as [Float])
    func `a speed no fan can have is unknown, and is never cut to fit`(speed: Float) async throws {
        let (source, controller) = await Self.found()
        controller.set("F0Ac", to: .float(speed))
        #expect(try await Self.sample(source) == [
            Self.speed(0): .unknown(.notReported), Self.speed(1): .known(2600.5),
        ])
        // Nor does a fan's limit have to be right for its speed to be shown, or the other way round.
        #expect(try await source.readFacts() as? FanFacts == FanFactsTests.both)
    }

    /// Four zero bytes are zero in either type. But a type the project does not know may mean something else.
    @Test func `a value of another type is unknown, even when it could pass for a speed`() async throws {
        let controller = ScriptedController(FanFixtures.turning)
        controller.set("F0Ac", to: .odd(type: "ui32", bytes: [0, 0, 0, 0]))
        let source = FanSource(open: controller.open)
        #expect(await source.capabilities() == Self.covered)
        #expect(try await Self.sample(source)[Self.speed(0)] == .unknown(.notReported))
    }

    // MARK: - Reads that fail

    @Test func `a refused call is a failed read, and the next read opens the driver anew`() async throws {
        let (source, controller) = await Self.found()
        #expect(controller.asked.classes.count == 1)
        controller.refuse(calls: .refused(268_435_459))
        await #expect(throws: SampleFailure.readFailed) { try await Self.sample(source) }
        // The connection it was refused on is closed.
        await controller.untilOpen(0)

        controller.refuse()
        #expect(try await Self.sample(source) == Self.readings)
        #expect(controller.asked.classes.count == 2)
        await controller.untilOpen(1)
        // One fan's refusal spoils the read too: the connection cannot be relied on.
        controller.set("F1Ac", to: .refused(5))
        await #expect(throws: SampleFailure.readFailed) { try await Self.sample(source) }
        await controller.untilOpen(0)
    }

    @Test func `a read in which no fan gives a speed has failed`() async {
        let (source, controller) = await Self.found()
        controller.set("F0Ac", to: nil)
        controller.set("F1Ac", to: nil)
        await #expect(throws: SampleFailure.readFailed) { try await Self.sample(source) }
        // The driver refused nothing, so the next read is made on the same connection.
        await #expect(throws: SampleFailure.readFailed) { try await Self.sample(source) }
        #expect(controller.asked.classes.count == 1)
    }

    @Test func `once fans were found, no answer in the same run takes them away, and a new run decides afresh`(
    ) async throws {
        let (source, controller) = await Self.found()
        for keys in [FanFixtures.none, [:], ["FNum": .byte(200)]] {
            controller.replace(with: keys)
            #expect(await source.capabilities() == Self.covered)
            await #expect(throws: SampleFailure.readFailed) { try await Self.sample(source) }
        }
        controller.replace(with: FanFixtures.turning)
        #expect(try await Self.sample(source) == Self.readings)

        controller.replace(with: FanFixtures.none)
        await source.connect(SourceRequests(of: FanMetric.source, on: SourceRequestLine()))
        #expect(await source.capabilities() == .unavailable(.hardwareAbsent))
    }

    // MARK: - The connection

    @Test func `one connection serves every read, and a key is asked how it is laid out once on it`() async throws {
        let (source, controller) = await Self.found()
        for _ in 0 ..< 5 {
            _ = try await Self.sample(source)
        }
        let asked = controller.asked
        #expect(asked.classes == ["AppleSMC"])
        #expect(asked.keys(Self.layout) == ["FNum", "F0Ac", "F1Ac"])
        // One read is two questions, which is what spike S2 measured.
        #expect(asked.keys(Self.value) == ["FNum"] + Array(repeating: ["F0Ac", "F1Ac"], count: 6).flatMap(\.self))
    }

    @Test func `the connection is closed when the source goes`() async {
        let controller = ScriptedController(FanFixtures.turning)
        do {
            let source = FanSource(open: controller.open)
            #expect(await source.capabilities() == Self.covered)
            await controller.untilOpen(1)
            #expect(await source.capabilities() == Self.covered)
        }
        await controller.untilOpen(0)
    }

    // MARK: - Requests that cannot look

    @Test func `a cancelled request concludes nothing, and repeats the last answer`() async throws {
        let controller = ScriptedController(FanFixtures.turning)
        let source = FanSource(open: controller.open)
        #expect(await inCancelledTask { await source.capabilities() } == SourceCapabilities(coverage: [:]))
        #expect(controller.asked.classes.isEmpty)
        // Its reads fail, so the sampler asks again within a minute.
        await #expect(throws: SampleFailure.readFailed) { try await Self.sample(source) }

        #expect(await source.capabilities() == Self.covered)
        #expect(await inCancelledTask { await source.capabilities() } == Self.covered)
        #expect(try await Self.sample(source) == Self.readings)
    }

    @Test func `behind a stuck call, a request repeats the last answer and a read fails`() async {
        let controller = ScriptedController(FanFixtures.turning)
        let reader = OffPoolReader(label: "test", patience: .seconds(3600))
        let source = FanSource(open: controller.open, reads: reader)
        #expect(await source.capabilities() == Self.covered)

        let stuck = StuckRead()
        let held = BackgroundCall { _ = try? await reader.run { () throws(SampleFailure) in stuck.block() } }
        await stuck.untilStarted()
        reader.expireCurrentRead()
        #expect(await source.capabilities() == Self.covered)
        await #expect(throws: SampleFailure.readFailed) { try await Self.sample(source) }
        stuck.release()
        await held.wait()
    }
}
