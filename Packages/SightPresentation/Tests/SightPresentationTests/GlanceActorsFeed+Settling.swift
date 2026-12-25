// SPDX-License-Identifier: Apache-2.0

@testable import SightPresentation

/// What a test waits for of Glance's agents, so that it never waits for time to pass, and what it asks of their reads.
extension GlanceActorsFeed {
    /// How many reads were asked for.
    var started: Int {
        reads.started
    }

    /// The first read's wait for a call.
    var firstRead: GlanceFirstRead {
        reads.firstRead
    }

    /// The last wording of a day that got too old.
    var wordingAgain: Task<Void, Never>? {
        reads.wordingAgain
    }

    /// Returns once the last read asked for has finished or been dropped.
    func settle() async {
        await reads.reading?.value
    }

    /// Returns once the limit of the last read asked for has passed and been acted on, or was called off.
    func settleLimit() async {
        await reads.limit?.value
    }

    /// Returns once the limit of the first read's wait for a call has passed and been acted on.
    func settleFirstRead() async {
        await firstRead.wait?.value
    }

    /// Returns once what is too old was worded again, or that was called off.
    func settleWordingAgain() async {
        await wordingAgain?.value
    }
}
