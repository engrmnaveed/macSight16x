// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// Which page of the Agents section is shown (views.md §14.0): the list (B6) or one session's page (B7, B8). The route
/// names a session by its identifier alone, which is not an observed value, and nothing of it is kept between runs.
struct AgentsRouteTests {
    private static let first = SessionID(rawValue: UUID())
    private static let second = SessionID(rawValue: UUID())

    @Test func `the list is no session's page`() {
        #expect(AgentsRoute.list.session == nil)
        #expect(!AgentsRoute.list.isSession)
    }

    @Test func `a session's page names its session`() {
        let route = AgentsRoute.session(Self.first)
        #expect(route.session == Self.first)
        #expect(route.isSession)
    }

    @Test func `routes are equal by the session they name`() {
        #expect(AgentsRoute.session(Self.first) == .session(Self.first))
        #expect(AgentsRoute.session(Self.first) != .session(Self.second))
        #expect(AgentsRoute.session(Self.first) != .list)
        #expect(Set([AgentsRoute.list, .session(Self.first), .session(Self.first)]).count == 2)
    }

    /// The route is a session's identifier and nothing else: a project, a program or a host name is observed data and
    /// has no place in a value that is compared, hashed and logged (hard rule 4).
    @Test func `a route holds an identifier and no name`() {
        let route = AgentsRoute.session(Self.first)
        let payload = Mirror(reflecting: route).children.map(\.value)
        #expect(payload.count == 1)
        #expect(payload.first is SessionID)
        #expect(Mirror(reflecting: AgentsRoute.list).children.isEmpty)
    }
}
