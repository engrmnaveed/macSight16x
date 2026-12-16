// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain

/// Where the activity timeline reads its inputs from: demo mode's sample day now (`DemoActivity`), the store once
/// live mode has a source of connections (M2-07).
///
/// `inputs(moment)` gives the grouper's inputs as a store that had read the connection stream from the start of the day
/// would give them at that moment: each change the stream reported by then, in the stream's order, then a watermark.
/// A later moment's changes begin with an earlier one's, so the feed applies only those it has not applied; a moment
/// that gives fewer changes than were applied (the clock set back) starts the grouping again.
public struct ActivitySource: Sendable {
    /// The inputs at a moment.
    let inputs: @Sendable (Date) -> [BurstGrouper.Input]

    /// Makes a source that reads the inputs at a moment.
    public init(inputs: @escaping @Sendable (Date) -> [BurstGrouper.Input]) {
        self.inputs = inputs
    }
}
