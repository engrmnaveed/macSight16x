// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightUI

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
///
/// `names` is what it can cover of a connection's host name, and is said when the source is made, before anything is
/// read: a day of addresses alone has another card than a day of names (views.md §15.9), and the page stands in that
/// card's columns while the day is read. It is `nil` where the source cannot say, as for a day whose runs have not been
/// read, and the page then stands in none.
public struct LedgerSource: Sendable {
    /// What the source can cover of the host names, or `nil` where it cannot say yet.
    let names: Coverage?

    /// What the day has gained since a position, at a moment.
    let inputs: @Sendable (LedgerPosition?, Date) async -> LedgerInputs

    /// Makes a source from what it can cover of the host names, and a function that gives what the day has gained since
    /// a position, as it stood at a moment.
    public init(names: Coverage?, inputs: @escaping @Sendable (LedgerPosition?, Date) async -> LedgerInputs) {
        self.names = names
        self.inputs = inputs
    }

    /// Which card the day will have, by the rule that a day read goes by (`LedgerCoverage.hasNoNames`).
    var card: NetworkCardKind? {
        names.map { $0 == .unavailable ? .byProgram : .byPlace }
    }
}
