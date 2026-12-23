// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain

/// Where the Agents list reads what it shows from: demo mode's sample day now (`DemoAgents`), the session engine and
/// the store once the app reads sessions (M2-12, A10).
///
/// `reading(moment)` gives everything the list needs as it stood at that moment, in one value, so a page is never made
/// from two moments. It is asked off the main actor, one read at a time, and may take its time: the feed drops a
/// reading that a later one has made stale. A source that is told to stop (the task it runs in is cancelled) may return
/// at once with anything, since nothing it then gives is shown.
public struct AgentsSource: Sendable {
    /// Everything the list reads, at a moment.
    let reading: @Sendable (Date) async -> AgentsReading

    /// Makes a source from a function that reads everything the list needs, as it stood at a moment.
    public init(reading: @escaping @Sendable (Date) async -> AgentsReading) {
        self.reading = reading
    }
}
