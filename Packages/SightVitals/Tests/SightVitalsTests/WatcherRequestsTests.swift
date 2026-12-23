// SPDX-License-Identifier: Apache-2.0

import Dispatch
import Foundation
@testable import SightVitals
import Synchronization
import Testing

/// What a watcher's handler can ask of the sampler through the run's requests, and that it asks nothing outside a run.
@Suite(.timeLimit(.minutes(10)))
struct WatcherRequestsTests {
    @Test func `each call passes to the run's requests: a read, the capabilities, and a read with the facts`() {
        let requests = WatcherRequests()
        let line = SourceRequestLine()
        requests.connect(SourceRequests(of: "watched", on: line))
        requests.readSoon()
        #expect(line.take() == .init(readSoon: ["watched"]))
        requests.capabilitiesChanged()
        #expect(line.take() == .init(capabilitiesChanged: ["watched"]))
        requests.readSoonWithFacts()
        #expect(line.take() == .init(readSoon: ["watched"], factsChanged: ["watched"]))
        // Many events that each ask for a read and the facts are one note of each.
        for _ in 0 ..< 1000 {
            requests.readSoonWithFacts()
        }
        #expect(line.take() == .init(readSoon: ["watched"], factsChanged: ["watched"]))
    }

    @Test func `before the first run, and once a run has ended, a call asks nothing`() {
        let requests = WatcherRequests()
        requests.readSoon()
        requests.capabilitiesChanged()
        requests.readSoonWithFacts()
        let line = SourceRequestLine()
        requests.connect(SourceRequests(of: "watched", on: line))
        #expect(line.take().isEmpty)
        line.close()
        requests.readSoon()
        requests.capabilitiesChanged()
        requests.readSoonWithFacts()
        #expect(line.take().isEmpty)
    }

    @Test func `a later run's requests take the place of the last run's`() {
        let requests = WatcherRequests()
        let first = SourceRequestLine()
        let second = SourceRequestLine()
        requests.connect(SourceRequests(of: "watched", on: first))
        requests.connect(SourceRequests(of: "watched", on: second))
        requests.readSoonWithFacts()
        #expect(first.take().isEmpty)
        #expect(second.take() == .init(readSoon: ["watched"], factsChanged: ["watched"]))
    }

    /// The handlers of the watchers whose events ask for a read and the facts.
    enum Handler: String, CaseIterable, CustomTestStringConvertible {
        case volume
        case path

        var testDescription: String {
            rawValue
        }

        func callAsFunction(_ requests: WatcherRequests) {
            switch self {
            case .volume: VolumeWatcher.handle(requests)
            case .path: NetworkPathWatcher.handle(nil, latest: NetworkPathWatcher.Latest(), requests: requests)
            }
        }
    }

    /// A take that came between two notes of one event would find the read without the facts, and leave the facts
    /// for the next second (docs/engineering/architecture.md §6.3). Here one thread takes the notes as often as it
    /// can, as the sampler would at its worst, from before the handler is first called until after it is last called
    /// on another thread, so a take lands just after the handler begins again and again. Every take finds the read
    /// and the facts together, or neither, whichever way the threads are scheduled.
    @Test(arguments: Handler.allCases)
    func `the sampler never takes an event's read without its facts, however the threads interleave`(
        handler: Handler
    ) {
        let requests = WatcherRequests()
        let line = SourceRequestLine()
        requests.connect(SourceRequests(of: "watched", on: line))
        let taking = Atomic(false)
        let handled = Atomic(false)
        let split = Atomic(0)
        let done = DispatchGroup()
        done.enter()
        done.enter()
        // Threads of their own, so neither waits for a worker that another test holds.
        Thread {
            taking.store(true, ordering: .sequentiallyConsistent)
            while !handled.load(ordering: .sequentiallyConsistent) {
                let notes = line.take()
                if notes.readSoon != notes.factsChanged {
                    split.add(1, ordering: .relaxed)
                }
            }
            done.leave()
        }.start()
        Thread {
            while !taking.load(ordering: .sequentiallyConsistent) {}
            for _ in 0 ..< 50000 {
                handler(requests)
            }
            handled.store(true, ordering: .sequentiallyConsistent)
            done.leave()
        }.start()
        done.wait()
        let last = line.take()
        #expect(last.readSoon == last.factsChanged)
        #expect(split.load(ordering: .relaxed) == 0)
    }
}
