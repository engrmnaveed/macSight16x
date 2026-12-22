// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Testing

struct ThermalSourceTests {
    static let level = MetricID(ThermalMetric.level)
    static let context = SampleContext(time: .now, sincePrevious: nil, isContinuous: false)

    @Test(arguments: [
        (ProcessInfo.ThermalState.nominal, ThermalLevel.nominal, 0.0),
        (.fair, .fair, 1),
        (.serious, .serious, 2),
        (.critical, .critical, 3),
    ])
    func `each state is its own level, with a number that history keeps`(
        state: ProcessInfo.ThermalState, level: ThermalLevel, value: Double
    ) async throws {
        #expect(ThermalLevel(state) == level)
        #expect(Double(level.rawValue) == value)
        #expect(try await ThermalSource { state }.sample(context: Self.context) == [Self.level: .known(value)])
    }

    @Test func `a state the app does not know is unknown, not the nearest one it does`() async throws {
        let later = try #require(ProcessInfo.ThermalState(rawValue: 4))
        #expect(ThermalLevel(later) == nil)
        #expect(try await ThermalSource { later }.sample(context: Self.context)
            == [Self.level: .unknown(.notReported)])
    }

    @Test func `the level is covered on every Mac, on the standard rule`() async {
        #expect(ThermalMetric.source.text == "thermal")
        #expect(ThermalMetric.level.text == "thermal.level")
        #expect(await ThermalSource().capabilities()
            == SourceCapabilities(coverage: [ThermalMetric.level: .exact], rule: .standard))
    }

    @Test func `this Mac reports a level the app knows`() async throws {
        let source = ThermalSource()
        let readings = try await source.sample(context: Self.context)
        #expect(readings[Self.level]?.isKnown == true)
        #expect(await source.capabilities().contradictions(in: readings).isEmpty)
    }
}
