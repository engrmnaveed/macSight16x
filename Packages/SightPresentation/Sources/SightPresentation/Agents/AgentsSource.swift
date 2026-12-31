// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain

/// Where the Agents list, Glance and the Now page read what they show from: demo mode's sample day (`DemoAgents`), or
/// the stored day and the session engine (`AgentsReader`).
///
/// `reading(moment)` gives everything they need as it stood at that moment, in one value, so a page is never made from
/// two moments. It is asked off the main actor. It may wait, but not block the thread it runs on, and has
/// `AgentsFeed.readLimit` to answer in. When a later read is asked for, the page is hidden or that time has passed, it
/// is told to stop (the task it runs in is cancelled), and may then return at once with anything, since nothing it
/// gives is shown or kept. Nobody waits for it to stop, so it may be asked again before it has.
public struct AgentsSource: Sendable {
    public typealias Session = @Sendable (SessionID, Date) async -> AgentSessionReading?
    let session: Session?
    private(set) var browsers: BrowserSessions?

    /// Everything a page reads, at a moment, or `nil` where that could not be read, which the page says.
    let reading: @Sendable (Date) async -> AgentsReading?

    /// Makes a source from a function that reads everything a page needs, as it stood at a moment, or gives `nil`
    /// where it could not.
    public init(session: Session? = nil, reading: @escaping @Sendable (Date) async -> AgentsReading?) {
        self.session = session
        self.reading = reading
    }

    /// The source of a live day: the one reader the app has of it, for every page that says who runs. Whoever tells a
    /// page that the day began again has told the reader first (`AgentsReader.dayBeganAgain()`), or the page would read
    /// the day before again.
    public init(_ reader: AgentsReader) {
        self.init(session: { await reader.reading(of: $0, at: $1) }, reading: { await reader.reading(at: $0) })
        browsers = reader.browsers
    }
}
