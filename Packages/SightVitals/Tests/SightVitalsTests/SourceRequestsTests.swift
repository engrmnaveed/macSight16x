// SPDX-License-Identifier: Apache-2.0

@testable import SightVitals
import Testing

/// The line a run's sources leave their requests on, without a sampler.
@Suite(.timeLimit(.minutes(1)))
struct SourceRequestsTests {
    static let battery = MetricSourceID("battery")
    static let power = MetricSourceID("power")

    @Test func `calls made before the sampler acts count as one`() async {
        let line = SourceRequestLine()
        let battery = SourceRequests(of: Self.battery, on: line)
        let power = SourceRequests(of: Self.power, on: line)
        for _ in 0 ..< 1000 {
            battery.capabilitiesChanged()
        }
        power.capabilitiesChanged()

        var arrivals = line.arrivals.makeAsyncIterator()
        #expect(await arrivals.next() != nil)
        #expect(line.takeCapabilitiesChanged() == [Self.battery, Self.power])
        #expect(line.takeCapabilitiesChanged().isEmpty)

        // A later call is a new arrival; the thousand before it left only the one.
        battery.capabilitiesChanged()
        #expect(await arrivals.next() != nil)
        #expect(line.takeCapabilitiesChanged() == [Self.battery])
        line.close()
        #expect(await arrivals.next() == nil)
    }

    @Test func `calls from many threads at once lose nothing`() async {
        let line = SourceRequestLine()
        await withTaskGroup(of: Void.self) { group in
            for _ in 0 ..< 8 {
                group.addTask {
                    for _ in 0 ..< 1000 {
                        SourceRequests(of: Self.battery, on: line).capabilitiesChanged()
                        SourceRequests(of: Self.power, on: line).capabilitiesChanged()
                    }
                }
            }
        }
        #expect(line.takeCapabilitiesChanged() == [Self.battery, Self.power])
    }

    @Test func `once the line is closed a call does nothing`() async {
        let line = SourceRequestLine()
        let requests = SourceRequests(of: Self.battery, on: line)
        requests.capabilitiesChanged()
        line.close()
        // What was waiting is gone with the run, and nothing more is taken.
        #expect(line.takeCapabilitiesChanged().isEmpty)
        requests.capabilitiesChanged()
        #expect(line.takeCapabilitiesChanged().isEmpty)
        var arrivals = line.arrivals.makeAsyncIterator()
        // The arrival that came before the close may still be read; after it the line has ended.
        while await arrivals.next() != nil {}
    }
}
