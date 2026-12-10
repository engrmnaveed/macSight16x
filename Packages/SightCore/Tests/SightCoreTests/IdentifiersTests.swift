// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import Testing

/// Passing one kind of identifier where another is expected is a compile error, so it
/// cannot be tested at run time. These tests check that each kind is its own type and
/// that every kind codes and compares the same way.
struct IdentifiersTests {
    private static let raw = UUID(uuidString: "00000000-0000-0000-0000-0000000000AB")!

    @Test func `every kind is a distinct type`() {
        let kinds: [any TypedIdentifier.Type] = [
            ActorID.self, SessionID.self, DestinationID.self, ScopeID.self,
            RuleID.self, EventID.self, CaptureID.self, ProjectID.self, HoldID.self,
        ]
        #expect(Set(kinds.map { ObjectIdentifier($0) }).count == kinds.count)
    }

    @Test func `every kind round-trips through JSON`() throws {
        try Self.roundTrip(ActorID(rawValue: Self.raw))
        try Self.roundTrip(SessionID(rawValue: Self.raw))
        try Self.roundTrip(DestinationID(rawValue: Self.raw))
        try Self.roundTrip(ScopeID(rawValue: Self.raw))
        try Self.roundTrip(RuleID(rawValue: Self.raw))
        try Self.roundTrip(EventID(rawValue: Self.raw))
        try Self.roundTrip(CaptureID(rawValue: Self.raw))
        try Self.roundTrip(ProjectID(rawValue: Self.raw))
        try Self.roundTrip(HoldID(rawValue: Self.raw))
    }

    private static func roundTrip<ID: TypedIdentifier>(_ identifier: ID) throws {
        let data = try JSONEncoder().encode(identifier)
        #expect(String(data: data, encoding: .utf8) == #""00000000-0000-0000-0000-0000000000AB""#)
        #expect(try JSONDecoder().decode(ID.self, from: data) == identifier)
    }
}
