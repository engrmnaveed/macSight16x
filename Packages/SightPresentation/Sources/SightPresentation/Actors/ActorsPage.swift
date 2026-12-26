// SPDX-License-Identifier: Apache-2.0

import Foundation

/// A page of who runs now that is read by the rules of `ActorsReads`: what stands under Glance's strip, and the Now
/// page. It says what a read does and shows what one gave; when to read, and which read counts, it is told.
@MainActor
protocol ActorsPage: AnyObject {
    /// What one read gives, worded, with the day it was worded from, so that it can be worded again.
    associatedtype Read: Sendable

    /// The work of a read at a moment, with what the page has at the time of the call, or `nil` with nothing to read
    /// from. It runs off the main actor, and gives `nil` where the day could not be read.
    func work(at moment: Date) -> (@Sendable () async -> Read?)?

    /// The work of wording the day of a read again, as it is at a later moment. It reads nothing.
    func work(again read: Read, at moment: Date) -> (@Sendable () async -> Read)?

    /// Whether what a read says of who runs may soon be otherwise with nothing to tell of it
    /// (`SessionsGoingOn.mayChangeSoon`), so that the page is read again soon.
    func mayChangeSoon(_ read: Read) -> Bool

    /// Lets go of what is shown, which then loads.
    func load()

    /// Shows a read, and keeps of it what the next one goes on from.
    func finished(_ read: Read)

    /// Shows a day that was worded again. Its rows are the ones they were, so nothing of it is kept for the next read.
    func wordedAgain(_ read: Read)

    /// Says that the connections could not be read: the source said so, or did not answer in time.
    func gaveUp()
}
