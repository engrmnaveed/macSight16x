// SPDX-License-Identifier: Apache-2.0

/// The level of the unified log at which a choice of data file is written (`DataFileChoice.log(to:)`).
enum DataFileLogLevel: Sendable, Hashable {
    /// Something worth keeping a record of: a copy is in use.
    case notice
    /// Something went wrong: no copy is in use.
    case error
}

extension DataFileOutcome {
    /// The level this outcome is logged at: an error when no copy is in use, since a release never ships a bundled
    /// copy that fails (the digest is compiled from the file in the same build), and a notice otherwise.
    var logLevel: DataFileLogLevel {
        copyInUse == nil ? .error : .notice
    }
}
