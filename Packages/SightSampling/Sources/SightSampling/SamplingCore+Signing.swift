// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

extension SamplingCore {
    /// The signatures a look wants, once the state has taken it in: every process it identified whose path it read or
    /// the state kept, ranked by `SigningOrder` with the focus of the attention in force and the processes the look saw
    /// holding an Internet socket. The check of a path that was kept fails, and that is its answer: the first pass
    /// waits for one of every program whose path is known (`FirstPass`).
    func signingRequests(_ found: LookFindings, focus: Set<ProcessKey>) -> [SigningRequest] {
        guard case let .success(list) = found.processes else { return [] }
        var holders: Set<ProcessKey> = []
        for (key, reading) in found.sockets {
            switch reading {
            case let .complete(sockets) where !sockets.isEmpty, let .stoppedAtCap(sockets) where !sockets.isEmpty:
                holders.insert(key)
            case .complete, .stoppedAtCap, .failed, .notRead:
                break
            }
        }
        return SigningOrder.requests(
            for: list.processes.compactMap { try? $0.facts.get() }.map { state.keepingPath($0) },
            focus: focus,
            socketHolders: holders
        )
    }

    /// The requests, each with the one above it that is checked first, by what the stream has said of who started
    /// whom.
    func linked(_ requests: [SigningRequest]) -> [SigningRequest] {
        SigningOrder.linked(requests) { key in
            state.running[key] ?? state.waiting[key] ?? state.table.process(key)
        }
    }
}
