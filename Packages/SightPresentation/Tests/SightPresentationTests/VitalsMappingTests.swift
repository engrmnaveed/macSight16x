// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// From the sampler's words to the views' (docs/engineering/views.md §1).
@Suite(.hangCeiling)
struct VitalsMappingTests {
    typealias Fix = Meter

    static let usage = CPUMetric.usage

    // MARK: - Availability

    @Test func `availability comes from the source's capabilities`() {
        #expect(VitalsMapping.availability(of: Self.usage, in: nil) == .notAnsweredYet)
        #expect(
            VitalsMapping.availability(of: Self.usage, in: .unavailable(.hardwareAbsent)) == .unavailable(.notOnThisMac)
        )
        #expect(
            VitalsMapping.availability(of: Self.usage, in: .unavailable(.interfaceMissing))
                == .unavailable(.notSupportedBySystem)
        )
        #expect(VitalsMapping
            .availability(of: Self.usage, in: SourceCapabilities(coverage: [Self.usage: .exact])) == .available)
        #expect(VitalsMapping
            .availability(of: Self.usage, in: SourceCapabilities(coverage: [Self.usage: .sampled])) == .available)
    }

    /// A source that can read, but not this metric, says no cause: the cause is the source's, and it gave none.
    @Test func `a metric the source does not cover cannot be read, with no cause given`() {
        let table = SourceCapabilities(coverage: [CPUMetric.user: .exact])
        #expect(VitalsMapping.availability(of: Self.usage, in: table) == .unavailable(nil))
        let left = SourceCapabilities(coverage: [Self.usage: .unavailable])
        #expect(VitalsMapping.availability(of: Self.usage, in: left) == .unavailable(nil))
    }

    @Test func `every reason a source cannot read has a word`() {
        let words = SourceUnavailableReason.allCases.map(VitalsMapping.unavailableReason)
        #expect(words == [.notOnThisMac, .notSupportedBySystem])
    }

    @Test func `a point is the sampler's point, field for field`() {
        let point = MetricPoint(time: Fix.start, value: .unknown(.notCovered))
        #expect(VitalsMapping.point(point) == VitalPoint(time: Fix.start, reading: .unknown(.notCovered)))
    }

    // MARK: - Interval

    @Test func `a reading is judged by the interval it was taken at`() {
        let rule = SamplingRule.standard
        let interval = { (isWatched: Bool, newest: Date?, since: Date?) in
            VitalsMapping.readInterval(rule: rule, isWatched: isWatched, newestReadAt: newest, watchedSince: since)
        }
        #expect(interval(true, Fix.at(2), Fix.at(1)) == 1)
        #expect(interval(true, Fix.at(1), Fix.at(1)) == 1)
        // Taken before the source was watched: at five seconds.
        #expect(interval(true, Fix.at(0), Fix.at(1)) == 5)
        #expect(interval(false, Fix.at(2), nil) == 5)
        #expect(interval(true, nil, Fix.at(1)) == 1)
    }

    @Test func `a source not read while unwatched is judged by its interval while watched`() {
        let rule = SamplingRule(whileWatched: .seconds(5), otherwise: nil)
        #expect(VitalsMapping
            .readInterval(rule: rule, isWatched: false, newestReadAt: Fix.start, watchedSince: nil) == 5)
        let slow = SamplingRule(whileWatched: .seconds(5), otherwise: .seconds(60))
        #expect(VitalsMapping
            .readInterval(rule: slow, isWatched: false, newestReadAt: Fix.start, watchedSince: nil) == 60)
    }

    // MARK: - Memory pressure

    static func series(_ reading: Observed<Double>?, at time: Date = Fix.start, gap: Bool = false) -> VitalSeries {
        VitalSeries(
            readInterval: 1,
            points: reading.map { [VitalPoint(time: time, reading: $0)] } ?? [],
            gaps: gap ? [ObservationGap(from: Fix.at(1), to: Fix.at(2), reason: .sourceFailed)!] : []
        )
    }

    static func pressure(
        _ reading: Observed<Double>?,
        at time: Date = Fix.start,
        gap: Bool = false
    ) -> MemoryPressureState {
        VitalsMapping.memoryPressure(series(reading, at: time, gap: gap), availability: .available, at: Fix.at(1))
    }

    @Test func `pressure's three levels are normal, elevated and high`() {
        #expect(Self.pressure(.known(0)) == .normal)
        #expect(Self.pressure(.known(1)) == .elevated)
        #expect(Self.pressure(.known(2)) == .high)
    }

    /// The source reports pressure only once the level has changed since it was made: that is not read yet.
    @Test func `pressure not reported yet is not read yet, not a failed read`() {
        #expect(Self.pressure(.unknown(.notReported)) == .notReadYet)
        #expect(Self.pressure(nil) == .notReadYet)
    }

    @Test func `pressure that is not a level, too old, or inside a gap is no reading`() {
        #expect(Self.pressure(.known(3)) == .noReading)
        #expect(Self.pressure(.known(1.5)) == .noReading)
        #expect(Self.pressure(.known(-1)) == .noReading)
        #expect(Self.pressure(.known(.nan)) == .noReading)
        #expect(Self.pressure(.known(.infinity)) == .noReading)
        #expect(Self.pressure(.known(2), at: Fix.at(-5)) == .noReading)
        #expect(Self.pressure(.known(2), gap: true) == .noReading)
    }

    @Test func `pressure follows the source's availability`() {
        let series = Self.series(.known(2))
        let state = { (availability: VitalAvailability) in
            VitalsMapping.memoryPressure(series, availability: availability, at: Fix.at(1))
        }
        #expect(state(.notAnsweredYet) == .notReadYet)
        #expect(state(.unavailable(.notOnThisMac)) == .unavailable(.notOnThisMac))
        #expect(state(.unavailable(nil)) == .unavailable(nil))
        #expect(Self.pressure(.unknown(.notCovered)) == .unavailable(nil))
    }

    // MARK: - Connectivity

    static func connectivity(_ reading: Observed<Double>?, at time: Date = Fix.start, gap: Bool = false)
        -> NetworkConnectivity?
    {
        VitalsMapping.connectivity(series(reading, at: time, gap: gap), availability: .available, at: Fix.at(1))
    }

    @Test func `connectivity's three states come from its reading`() {
        #expect(Self.connectivity(.known(0)) == .notConnected)
        #expect(Self.connectivity(.known(1)) == .needsConnection)
        #expect(Self.connectivity(.known(2)) == .connected)
    }

    /// No current reading claims nothing, so Glance never says "offline" on a guess.
    @Test func `connectivity with no current reading is nothing`() {
        #expect(Self.connectivity(nil) == nil)
        #expect(Self.connectivity(.unknown(.notReported)) == nil)
        #expect(Self.connectivity(.known(3)) == nil)
        #expect(Self.connectivity(.known(0.5)) == nil)
        #expect(Self.connectivity(.known(0), at: Fix.at(-5)) == nil)
        #expect(Self.connectivity(.known(0), gap: true) == nil)
        let notConnected = Self.series(.known(0))
        #expect(VitalsMapping.connectivity(notConnected, availability: .notAnsweredYet, at: Fix.at(1)) == nil)
        #expect(VitalsMapping.connectivity(notConnected, availability: .unavailable(nil), at: Fix.at(1)) == nil)
    }
}
