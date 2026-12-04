// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
@testable import SightVitals
import Testing

/// Reads this Mac. Asserts only what holds on any Mac, including a virtual one with no Wi-Fi.
struct NetworkSourceTests {
    static let start = Date(timeIntervalSinceReferenceDate: 0)
    static let first = SampleContext(time: start, sincePrevious: nil, isContinuous: false)
    static let next = SampleContext(time: start.addingTimeInterval(1), sincePrevious: .seconds(1), isContinuous: true)

    /// The name the system gives this Mac's loopback interface.
    static func loopbackName() throws -> ObservedString {
        let interfaces = try #require(NetworkCounterReader.read())
        return try #require(interfaces.first { $0.linkType == UInt8(IFT_LOOP) }).name
    }

    static func value(_ reading: Observed<Double>?) throws -> Double {
        guard case let .known(value) = reading else {
            Issue.record("Expected a known reading, got \(String(describing: reading))")
            throw CancellationError()
        }
        return value
    }

    @Test func `the source can read and covers every network metric exactly`() async {
        let source = NetworkSource()
        let capabilities = await source.capabilities()
        #expect(source.id == "network")
        #expect(capabilities.isAvailable)
        #expect(capabilities.rule == .standard)
        #expect(Set(capabilities.coverage.keys) == Set(NetworkMetrics.all))
        #expect(capabilities.coverage.values.allSatisfy { $0 == .exact })
    }

    @Test func `two reads are honest, and every known figure is a count or a rate`() async throws {
        let source = NetworkSource()
        let capabilities = await source.capabilities()
        for context in [Self.first, Self.next] {
            let readings = try await source.sample(context: context)
            #expect(capabilities.contradictions(in: readings).isEmpty)
            for (metric, reading) in readings {
                guard case let .known(value) = reading else { continue }
                #expect(value >= 0 && value.isFinite, "\(metric.name.text)")
                #expect(value == value.rounded() || metric.name.text.hasSuffix(".rate"), "\(metric.name.text)")
            }
            let all = readings.filter { $0.key.name == NetworkMetrics.interfaceReceived }
            let sumOfAll = try all.values.reduce(0) { try $0 + Self.value($1) }
            if case let .known(total) = readings[MetricID(NetworkMetrics.received)] {
                #expect(total <= sumOfAll)
            }
        }
    }

    @Test func `the first read has no rates`() async throws {
        let readings = try await NetworkSource().sample(context: Self.first)
        let rates = readings.filter { $0.key.name.text.hasSuffix(".rate") }
        #expect(!rates.isEmpty)
        #expect(rates.values.allSatisfy { $0 == .unknown(.notReported) })
    }

    @Test func `traffic on loopback shows in the loopback interface's counters and rates`() async throws {
        let source = NetworkSource()
        let loopback = try MetricInstance.named(Self.loopbackName())
        let before = try await source.sample(context: Self.first)
        try Loopback.sendDatagrams(count: 50, size: 1000)
        let after = try await source.sample(context: Self.next)

        // Other software may use loopback too, so a counter grows by at least what this test sent. A counter that
        // went backwards (reset, or wrapped on a system that wraps) must leave its rate unknown instead.
        for (counter, rate) in [
            (NetworkMetrics.interfaceReceived, NetworkMetrics.interfaceReceivedRate),
            (NetworkMetrics.interfaceSent, NetworkMetrics.interfaceSentRate),
        ] {
            let growth = try Self.value(after[MetricID(counter, instance: loopback)])
                - Self.value(before[MetricID(counter, instance: loopback)])
            let reading = after[MetricID(rate, instance: loopback)]
            if growth < 0 {
                #expect(reading == .unknown(.notReported))
            } else {
                #expect(growth >= 50000)
                #expect(try Self.value(reading) >= 50000)
            }
        }
    }

    @Test func `the facts list the loopback interface, up, with its address, and not counted`() async throws {
        let facts = try await NetworkSource().interfaces()
        let loopback = try Self.loopbackName()
        let entry = try #require(facts.first { $0.name == loopback })
        #expect(entry.isUp)
        #expect(entry.ipv4Addresses.contains(NetworkAddress("127.0.0.1")))
        #expect(entry.kind.map(\.countsTowardTotals) != .known(true))
        #expect(Set(facts.map(\.name)).count == facts.count)
    }
}
