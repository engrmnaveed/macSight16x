// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import SwiftUI
import Testing

/// What the Used by cell draws beside its marks (views.md §15.3), seen in its pixels: `NetworkLedgerTests` holds how a
/// count is written, "+31" or "31+", and this that the cell writes it for the users it was given.
@MainActor
struct NetworkUsersCellTests {
    private func pixels(isAtLeast: Bool) throws -> Pixels {
        let users = NetworkRow.Users(
            actors: [.agent, .other, .other], more: 30, isAtLeast: isAtLeast, spoken: ""
        )
        #expect(users.shown.rest == 31)
        let cell = NetworkUsersCell(users: users, place: 0)
            .frame(width: NetworkLayout.usedByColumn, height: 36)
        return try WindowCheck.pixels(of: cell, scheme: .light)
    }

    /// The largest difference of one channel anywhere in two pictures of one size.
    private func difference(_ one: Pixels, _ other: Pixels) -> Int {
        #expect(one.width == other.width && one.height == other.height)
        return zip(one.bytes, other.bytes).map { abs(Int($0) - Int($1)) }.max() ?? 0
    }

    @Test func `a count of users that is the least there may be is not drawn as exact`() throws {
        let atLeast = try pixels(isAtLeast: true)
        #expect(try difference(atLeast, pixels(isAtLeast: true)) <= 2, "one cell drawn twice")
        #expect(try difference(atLeast, pixels(isAtLeast: false)) > 60, "31+ and +31")
    }
}
