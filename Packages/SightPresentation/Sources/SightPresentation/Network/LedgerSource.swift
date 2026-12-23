// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain

/// Where the destinations list reads the day's connections from: demo mode's sample day now (`DemoNetwork`), the store
/// once the app has a source of connections (M2-13, P7).
///
/// `inputs(position, moment)` gives what the day has gained since a position, as it stood at that moment, or the day
/// from its start when there is no position, or when what was told up to it no longer holds (`LedgerInputs` says what a
/// source keeps to, `LedgerBook` when it begins again). It is asked off the main actor. It may wait, but not block the
/// thread it runs on, and has `NetworkFeed.readLimit` to answer in, all the parts of a heavy day together. When a later
/// read is asked for, the list is hidden or that time has passed, it is told to stop (the task it runs in is
/// cancelled), and may then return at once with anything, since nothing it gives is kept. The feed does not wait for it
/// to stop, so it may be asked again before it has, and then from the same position.
public struct LedgerSource: Sendable {
    /// What the day has gained since a position, at a moment.
    let inputs: @Sendable (LedgerPosition?, Date) async -> LedgerInputs

    /// Makes a source from a function that gives what the day has gained since a position, as it stood at a moment.
    public init(inputs: @escaping @Sendable (LedgerPosition?, Date) async -> LedgerInputs) {
        self.inputs = inputs
    }
}
