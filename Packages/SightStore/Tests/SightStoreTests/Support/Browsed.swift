// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightFlows
@testable import SightStore
import Testing

/// A store that kept where a browser connected, before it was told that the app is one: the browser connected to
/// 203.0.113.7 alone and to 203.0.113.8, and another app to 203.0.113.8 between its two connections there.
struct Browsed {
    let fixture: FlowStoreFixture
    let browser = Made.appKey("/Applications/Browser.app")

    static func make() async throws -> Browsed {
        let browsed = try await Browsed(fixture: FlowStoreFixture.make())
        try await browsed.fixture.ageContactHistory()
        let browser = try Made.app("/Applications/Browser.app", process: Made.process(4242))
        let other = try Made.app("/Applications/Other.app", process: Made.process(5000))
        var alone = try MadeFlow.exact(1, browser)
        alone.end = try FlowEnd(time: Made.time(6), isExact: true, isInsideGap: false)
        try await browsed.fixture.write(
            alone.opened(browsed.fixture.exact),
            MadeFlow.seen(2, at: 2, to: 8, browser).opened(browsed.fixture.looks),
            MadeFlow.seen(3, at: 20, to: 8, other).opened(browsed.fixture.looks),
            MadeFlow.seen(4, at: 90, to: 8, browser).opened(browsed.fixture.looks)
        )
        return browsed
    }

    /// The id the store gave an actor's row.
    func actor(_ name: String) async throws -> Int64 {
        let found = try await fixture.rows("SELECT id FROM actor WHERE name = '\(name)'").first?.first
        return try #require(found.flatMap { Int64($0) })
    }

    /// Writes roll-up rows of a table straight into it: the job that makes them comes later.
    func insert(_ rows: [Columns], into table: String) async throws {
        try await fixture.flows.pool.write { connection in
            for row in rows {
                try FlowRows.write(table, row, in: connection)
            }
        }
    }
}
