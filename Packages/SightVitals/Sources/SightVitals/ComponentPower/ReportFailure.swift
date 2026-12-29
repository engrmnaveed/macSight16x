// SPDX-License-Identifier: Apache-2.0

/// Why there is no subscription to the counters of the Mac's components.
enum ReportFailure: Error, Equatable {
    /// macOS does not have the library, or the library lacks one of the functions.
    case noLibrary
    /// The library lists no channel of the group, or none that is wanted.
    case noChannels
    /// The library made no subscription, or no report on it.
    case refused
    /// None of the channels gives a figure that can be used.
    case noFigures
    /// There are counters, of parts that always use power, and they stand still: they count nothing on this Mac.
    case standingStill
}
