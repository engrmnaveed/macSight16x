// SPDX-License-Identifier: Apache-2.0

@testable import SightVitals
import Testing

/// What a watcher's handler can ask of the sampler through the run's requests, and that it asks nothing outside a run.
struct WatcherRequestsTests {
    @Test func `each call passes to the run's requests: a read, the capabilities and the facts`() {
        let requests = WatcherRequests()
        let line = SourceRequestLine()
        requests.connect(SourceRequests(of: "watched", on: line))
        requests.readSoon()
        #expect(line.take() == .init(readSoon: ["watched"]))
        requests.capabilitiesChanged()
        #expect(line.take() == .init(capabilitiesChanged: ["watched"]))
        requests.factsChanged()
        #expect(line.take() == .init(factsChanged: ["watched"]))
        // One event may ask for a read and the facts together; many such events are one note of each.
        for _ in 0 ..< 1000 {
            requests.readSoon()
            requests.factsChanged()
        }
        #expect(line.take() == .init(readSoon: ["watched"], factsChanged: ["watched"]))
    }

    @Test func `before the first run, and once a run has ended, a call asks nothing`() {
        let requests = WatcherRequests()
        requests.readSoon()
        requests.capabilitiesChanged()
        requests.factsChanged()
        let line = SourceRequestLine()
        requests.connect(SourceRequests(of: "watched", on: line))
        #expect(line.take().isEmpty)
        line.close()
        requests.readSoon()
        requests.capabilitiesChanged()
        requests.factsChanged()
        #expect(line.take().isEmpty)
    }

    @Test func `a later run's requests take the place of the last run's`() {
        let requests = WatcherRequests()
        let first = SourceRequestLine()
        let second = SourceRequestLine()
        requests.connect(SourceRequests(of: "watched", on: first))
        requests.connect(SourceRequests(of: "watched", on: second))
        requests.factsChanged()
        #expect(first.take().isEmpty)
        #expect(second.take() == .init(factsChanged: ["watched"]))
    }
}
