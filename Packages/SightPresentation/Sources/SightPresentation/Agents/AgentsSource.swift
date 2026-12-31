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
    let browsers: BrowserSessions

    /// Everything a page reads, at a moment, or `nil` where that could not be read, which the page says.
    private let read: @Sendable (Date) async -> AgentsReading?

    func reading(_ moment: Date) async -> (day: AgentsReading, edition: BrowserSessions.Edition)? {
        let edition = browsers.edition
        guard let given = await read(moment), edition.isCurrent,
              given.edition?
                  .belongs(to: browsers) ?? (browsers.isSample && edition.ids.isSubset(of: given.ledger.browsers))
        else { return nil }
        return (given, edition)
    }

    public init(
        browsers: BrowserSessions.Sample, session: Session? = nil,
        reading: @escaping @Sendable (Date) async -> AgentsReading?
    ) {
        self.init(browsers: BrowserSessions(browsers), session: session, reading: reading)
    }

    /// Makes a source from a function that reads everything a page needs, as it stood at a moment, or gives `nil`
    /// where it could not.
    public init(
        browsers: BrowserSessions, session: Session? = nil, reading: @escaping @Sendable (Date) async -> AgentsReading?
    ) {
        self.browsers = browsers
        self.session = session
        read = reading
    }

    /// All live pages read the same stored day.
    public init(_ reader: AgentsReader) {
        self.init(
            browsers: reader.browsers, session: { await reader.reading(of: $0, at: $1) },
            reading: { await reader.reading(at: $0) }
        )
    }
}
