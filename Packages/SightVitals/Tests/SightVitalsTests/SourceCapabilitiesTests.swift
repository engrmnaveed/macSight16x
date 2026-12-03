// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightVitals
import Testing

struct SourceCapabilitiesTests {
    static let total = MetricName("cpu.usage")
    static let perCore = MetricName("cpu.core.usage")
    static let efficiency = MetricName("cpu.efficiency.usage")
    static let unlisted = MetricName("cpu.unlisted")

    static let cpu = SourceCapabilities(
        coverage: [total: .exact, perCore: .exact, efficiency: .unavailable],
        rule: .standard
    )

    @Test func `coverage is what the table says, and unavailable for a name it leaves out`() {
        #expect(Self.cpu.isAvailable)
        #expect(Self.cpu.coverage(of: Self.total) == .exact)
        #expect(Self.cpu.coverage(of: Self.efficiency) == .unavailable)
        #expect(Self.cpu.coverage(of: Self.unlisted) == .unavailable)
    }

    @Test(arguments: SourceUnavailableReason.allCases)
    func `an unavailable source covers nothing`(reason: SourceUnavailableReason) {
        let capabilities = SourceCapabilities.unavailable(reason)
        #expect(!capabilities.isAvailable)
        #expect(capabilities.unavailableReason == reason)
        #expect(capabilities.coverage.isEmpty)
        #expect(capabilities.coverage(of: Self.total) == .unavailable)
    }

    @Test func `honest readings contradict nothing`() {
        let readings: MetricReadings = [
            MetricID(Self.total): .known(0.42),
            MetricID(Self.perCore, instance: .index(0)): .known(0.9),
            MetricID(Self.perCore, instance: .index(1)): .unknown(.notReported),
            MetricID(Self.efficiency): .unknown(.notCovered),
        ]
        #expect(Self.cpu.contradictions(in: readings).isEmpty)
    }

    @Test func `a value for a metric the source cannot know is a contradiction`() {
        let readings: MetricReadings = [
            MetricID(Self.total): .known(0.42),
            MetricID(Self.efficiency): .known(0),
            MetricID(Self.unlisted): .known(1),
        ]
        #expect(Self.cpu.contradictions(in: readings) == [Self.efficiency, Self.unlisted])
    }

    @Test func `the wrong reason for a missing reading is a contradiction`() {
        let readings: MetricReadings = [
            MetricID(Self.total): .unknown(.notCovered),
            MetricID(Self.efficiency): .unknown(.notReported),
        ]
        #expect(Self.cpu.contradictions(in: readings) == [Self.total, Self.efficiency])
    }

    @Test func `any value from an unavailable source is a contradiction`() {
        let readings: MetricReadings = [MetricID(Self.total): .known(0.42)]
        #expect(SourceCapabilities.unavailable(.interfaceMissing).contradictions(in: readings) == [Self.total])
    }

    @Test(arguments: [
        cpu,
        SourceCapabilities(coverage: [total: .sampled], rule: SamplingRule(whileWatched: .seconds(5), otherwise: nil)),
        SourceCapabilities.unavailable(.hardwareAbsent),
    ])
    func `capabilities survive coding`(capabilities: SourceCapabilities) throws {
        #expect(try Coding.throughJSON(capabilities) == capabilities)
        #expect(try Coding.throughPropertyList(capabilities) == capabilities)
    }

    @Test func `an unavailable source decodes with no coverage, whatever the data says`() throws {
        let text = #"""
        {"unavailableReason":"interfaceMissing","coverage":{"cpu.usage":"exact"},\#
        "rule":{"whileWatched":[1,0],"otherwise":[5,0]}}
        """#
        let decoded = try Coding.decode(SourceCapabilities.self, fromJSON: text)
        #expect(decoded == .unavailable(.interfaceMissing))
        #expect(decoded.coverage(of: Self.total) == .unavailable)
    }

    @Test func `coverage codes as an object keyed by metric name`() throws {
        let capabilities = SourceCapabilities(coverage: [Self.total: .exact], rule: .standard)
        #expect(try Coding.json(capabilities) == #"""
        {"coverage":{"cpu.usage":"exact"},"rule":{"otherwise":[0,5000000000000000000],\#
        "whileWatched":[0,1000000000000000000]}}
        """#)
    }
}
