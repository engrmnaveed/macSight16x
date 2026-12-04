// SPDX-License-Identifier: Apache-2.0

import Network
import SightCore
@testable import SightVitals
import Testing

struct NetworkPathStateTests {
    typealias Fixture = NetworkFixtures

    @Test(arguments: [
        (NWPath.Status.satisfied, NetworkConnectivity.connected),
        (.unsatisfied, .notConnected),
        (.requiresConnection, .needsConnection),
    ])
    func `each status the monitor reports has a state`(status: NWPath.Status, connectivity: NetworkConnectivity) {
        let state = NetworkPathState(status: status, isExpensive: true, isConstrained: false)
        #expect(state == NetworkPathState(connectivity: connectivity, isExpensive: true, isConstrained: false))
    }

    @Test func `the state's values are fixed`() {
        #expect(NetworkConnectivity.allCases.map(\.rawValue) == [0, 1, 2])
        #expect(NetworkPathFlag.allCases.map(\.rawValue) == [0, 1])
    }

    @Test func `before the monitor answers, the path is unknown`() {
        let readings = NetworkReadings.pathReadings(nil)
        #expect(readings == [
            Fixture.id(NetworkMetrics.connectivity): .unknown(.notReported),
            Fixture.id(NetworkMetrics.expensive): .unknown(.notReported),
            Fixture.id(NetworkMetrics.constrained): .unknown(.notReported),
        ])
        #expect(NetworkSource.available.contradictions(in: readings).isEmpty)
    }

    @Test func `a connected path says whether it is expensive and constrained`() {
        let readings = NetworkReadings.pathReadings(
            NetworkPathState(connectivity: .connected, isExpensive: true, isConstrained: false)
        )
        #expect(readings == [
            Fixture.id(NetworkMetrics.connectivity): .known(2),
            Fixture.id(NetworkMetrics.expensive): .known(1),
            Fixture.id(NetworkMetrics.constrained): .known(0),
        ])
        #expect(NetworkSource.available.contradictions(in: readings).isEmpty)
    }

    @Test(arguments: [NetworkConnectivity.notConnected, .needsConnection])
    func `without a path, expensive and constrained are unknown`(connectivity: NetworkConnectivity) {
        let readings = NetworkReadings.pathReadings(
            NetworkPathState(connectivity: connectivity, isExpensive: false, isConstrained: true)
        )
        #expect(readings == [
            Fixture.id(NetworkMetrics.connectivity): .known(Double(connectivity.rawValue)),
            Fixture.id(NetworkMetrics.expensive): .unknown(.notReported),
            Fixture.id(NetworkMetrics.constrained): .unknown(.notReported),
        ])
        #expect(NetworkSource.available.contradictions(in: readings).isEmpty)
    }

    @Test func `the path's readings come with every read`() {
        let path = NetworkPathState(connectivity: .connected, isExpensive: false, isConstrained: true)
        let readings = NetworkReadings.make(
            current: Fixture.snapshot(Fixture.steady(), counting: Fixture.steadyCounted),
            previous: nil,
            elapsed: nil,
            path: path
        )
        #expect(readings[Fixture.id(NetworkMetrics.connectivity)] == .known(2))
        #expect(readings[Fixture.id(NetworkMetrics.constrained)] == .known(1))
    }
}
