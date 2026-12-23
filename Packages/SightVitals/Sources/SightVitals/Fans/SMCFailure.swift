// SPDX-License-Identifier: Apache-2.0

/// Why the System Management Controller could not be asked. That it has no such key is an answer, not one of these.
enum SMCFailure: Error, Equatable {
    /// No driver of the class was found.
    case noDriver
    /// macOS refused to open the driver, or a call to it, with this status.
    case refused(Int32)
}
