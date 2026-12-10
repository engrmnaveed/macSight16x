// SPDX-License-Identifier: Apache-2.0

/// Why a fact about a process could not be read.
public enum ReadFailure: Sendable, Equatable {
    /// No process has this id. It may have exited.
    case noSuchProcess
    /// The system does not let this user read it.
    case notPermitted
    /// Any other system error or status, as the number the system returned.
    case other(Int32)

    /// The words printed for it.
    public var text: String {
        switch self {
        case .noSuchProcess: "no such process"
        case .notPermitted: "not permitted"
        case let .other(code): "error \(code)"
        }
    }
}
