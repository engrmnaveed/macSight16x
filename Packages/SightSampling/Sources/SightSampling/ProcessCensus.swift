// SPDX-License-Identifier: Apache-2.0

import SightCore

/// One look's process list, by pid: what the look can say about each process it knew before.
struct ProcessCensus {
    /// What a look can say about a process it knew before.
    enum Status {
        /// The look read it, with these facts.
        case identified(ProcessFacts)
        /// It is gone: its pid is not listed in a complete list, its pid went to another process, or it exited before
        /// it could be read.
        case gone
        /// The look cannot tell: its pid is listed but could not be read, or the list stopped at its cap first.
        case unread
    }

    /// The first reading of each pid, as listed.
    private var byPID: [Int32: Result<ProcessFacts, ReadFailure>] = [:]

    /// Every process the look identified, in the order listed, each pid once.
    private(set) var identified: [ProcessFacts] = []

    /// How many listed pids could not even be identified: refused or not supported.
    private(set) var unidentified = 0

    /// Whether the list holds every process.
    let isComplete: Bool

    /// Makes the census of a list. `completing` gives the facts to take for those read of a process: with the path the
    /// stream holds for it where the system no longer gives one (`SamplingState.keepingPath(_:)`).
    init(_ list: ProcessList, completing: (ProcessFacts) -> ProcessFacts) {
        isComplete = list.isComplete
        for reading in list.processes where byPID[reading.pid] == nil {
            switch reading.facts {
            case let .success(facts) where facts.key.pid != reading.pid:
                // A reading whose key is not of the pid listed cannot be placed: it is not identified.
                byPID[reading.pid] = .failure(.notSupported)
                unidentified += 1
            case let .success(read):
                let facts = completing(read)
                byPID[reading.pid] = .success(facts)
                identified.append(facts)
            case let .failure(failure):
                byPID[reading.pid] = .failure(failure)
                unidentified += failure == .gone ? 0 : 1
            }
        }
    }

    /// Whether the process may still be there: its pid is listed and not under another key, or the look cannot tell.
    /// A reading of `gone` does not count against it: two reads of a zombie can disagree.
    func mayStillBe(_ key: ProcessKey) -> Bool {
        switch byPID[key.pid] {
        case nil: !isComplete
        case let .success(facts): facts.key == key || facts.key.pid != key.pid
        case .failure: true
        }
    }

    /// What this look says about a process known by its key.
    func status(of key: ProcessKey) -> Status {
        switch byPID[key.pid] {
        case nil: isComplete ? .gone : .unread
        case let .success(facts): facts.key == key ? .identified(facts) : .gone
        case .failure(.gone): .gone
        case .failure: .unread
        }
    }
}
