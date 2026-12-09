// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What the provider reported about the process the system holds responsible for this one.
public enum Responsibility: Sendable, Codable, Hashable {
    /// The process is responsible for itself.
    case itself

    /// Another process is responsible for it.
    case another(ProcessKey)

    /// The provider did not report it, and why.
    case notReported(UnknownReason)
}

extension Responsibility {
    /// What a record says about the process responsible for it.
    init(of record: ObservedProcess) {
        switch record.responsible {
        case let .known(key): self = key == record.key ? .itself : .another(key)
        case let .unknown(reason): self = .notReported(reason)
        }
    }
}
