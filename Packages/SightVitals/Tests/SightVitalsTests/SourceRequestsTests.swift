// SPDX-License-Identifier: Apache-2.0

@testable import SightVitals
import Testing

/// The line a run's sources leave their requests on, without a sampler.
@Suite(.timeLimit(.minutes(10)))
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
        #expect(line.take().capabilitiesChanged == [Self.battery, Self.power])
        #expect(line.take().capabilitiesChanged.isEmpty)

        // Once the sampler has found the line empty and armed it, a later call is a new arrival; the thousand
        // before it left only the one.
        line.arm()
        battery.capabilitiesChanged()
        #expect(await arrivals.next() != nil)
        #expect(line.take().capabilitiesChanged == [Self.battery])
        line.close()
        #expect(await arrivals.next() == nil)
    }

    @Test func `while notes keep coming the line stays quiet, and arming it with notes waiting signals`() async {
        let line = SourceRequestLine()
        let battery = SourceRequests(of: Self.battery, on: line)
        let power = SourceRequests(of: Self.power, on: line)
        var arrivals = line.arrivals.makeAsyncIterator()
        battery.readSoon()
        #expect(await arrivals.next() != nil)
        #expect(line.take() == .init(readSoon: [Self.battery]))

        // Not armed again: notes are kept, and no arrival waits for them.
        for _ in 0 ..< 1000 {
            battery.readSoon()
            power.capabilitiesChanged()
        }
        line.close()
        #expect(await arrivals.next() == nil)

        let quiet = SourceRequestLine()
        var quietArrivals = quiet.arrivals.makeAsyncIterator()
        SourceRequests(of: Self.power, on: quiet).readSoon()
        #expect(await quietArrivals.next() != nil)
        SourceRequests(of: Self.power, on: quiet).capabilitiesChanged()
        // Arming the line while a note waits yields an arrival at once, so the note is not left behind.
        quiet.arm()
        #expect(await quietArrivals.next() != nil)
        #expect(quiet.take() == .init(capabilitiesChanged: [Self.power], readSoon: [Self.power]))
        quiet.close()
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
        #expect(line.take().capabilitiesChanged == [Self.battery, Self.power])
    }

    @Test func `a read asked for with the facts is one note: one arrival, and taken whole`() async {
        let line = SourceRequestLine()
        var arrivals = line.arrivals.makeAsyncIterator()
        SourceRequests(of: Self.power, on: line).readSoonWithFacts()
        #expect(await arrivals.next() != nil)
        #expect(line.take() == .init(readSoon: [Self.power], factsChanged: [Self.power]))
        #expect(line.take().isEmpty)
        line.close()
        #expect(await arrivals.next() == nil)
    }

    @Test func `once the line is closed a call does nothing`() async {
        let line = SourceRequestLine()
        let requests = SourceRequests(of: Self.battery, on: line)
        requests.capabilitiesChanged()
        line.close()
        // What was waiting is gone with the run, and nothing more is taken.
        #expect(line.take().capabilitiesChanged.isEmpty)
        requests.capabilitiesChanged()
        #expect(line.take().capabilitiesChanged.isEmpty)
        var arrivals = line.arrivals.makeAsyncIterator()
        // The arrival that came before the close may still be read; after it the line has ended.
        while await arrivals.next() != nil {}
    }
}
