// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Every refusal of the decoder inside the sections' records, each from the fixture table's bytes with one thing
/// changed and the checksum made right again, so that the rule under test is the one that refuses.
@Suite("Table decoder: refusals in records")
struct TableDecoderRecordTests {
    @Test func `records out of order, or one record twice, are refused`() throws {
        #expect(Patch.sealed { $0.swap(.actors, 0, 1) } == .recordsOutOfOrder(.actors))
        #expect(Patch.sealed { $0.copy(.actors, from: 0, to: 1) } == .recordsOutOfOrder(.actors))
        #expect(Patch.sealed { $0.swap(.services, 0, 1) } == .recordsOutOfOrder(.services))
        #expect(Patch.sealed { $0.swap(.classes, 0, 1) } == .recordsOutOfOrder(.classes))
        #expect(Patch.sealed { $0.swap(.scopes, 0, 1) } == .recordsOutOfOrder(.scopes))
        #expect(Patch.sealed { $0.swap(.rules, 0, 1) } == .recordsOutOfOrder(.rules))
        #expect(Patch.sealed { $0.copy(.rules, from: 0, to: 1) } == .recordsOutOfOrder(.rules))
        #expect(Patch.sealed { $0.swap(.grants, 0, 1) } == .recordsOutOfOrder(.grants))
        #expect(Patch.sealed { $0.swap(.sessions, 0, 1) } == .recordsOutOfOrder(.sessions))
        #expect(Patch.sealed { $0.swap(.knownNames, 0, 1) } == .recordsOutOfOrder(.knownNames))
        #expect(Patch.sealed { $0.swap(.knownAddresses, 0, 1) } == .recordsOutOfOrder(.knownAddresses))
        #expect(Patch.sealed { $0.swap(.usualUpload, 0, 1) } == .recordsOutOfOrder(.usualUpload))
        #expect(Patch.sealed { $0.swap(.paused, 0, 1) } == .recordsOutOfOrder(.paused))
        // Within one list of a scope.
        let patch = Patch()
        let mayReach = patch.entries(scope: patch.codingScope, list: 2)
        try #require(mayReach.names.count >= 2 && mayReach.addresses.count >= 2)
        #expect(Patch.sealed { $0.swap(.nameEntries, mayReach.names.lowerBound, mayReach.names.lowerBound + 1) }
            == .recordsOutOfOrder(.nameEntries))
        #expect(Patch.sealed { patch in
            patch.swap(.addressEntries, mayReach.addresses.lowerBound, mayReach.addresses.lowerBound + 1)
        } == .recordsOutOfOrder(.addressEntries))
        #expect(Patch.sealed { patch in
            patch.copy(.addressEntries, from: mayReach.addresses.lowerBound, to: mayReach.addresses.lowerBound + 1)
        } == .recordsOutOfOrder(.addressEntries))
        let groups = (0 ..< patch.section(.scopes).count).flatMap { scope in
            (0 ..< 3).map { patch.entries(scope: scope, list: $0).groups }
        }
        let pair = try #require(groups.first { $0.count >= 2 })
        #expect(Patch.sealed { $0.swap(.groupEntries, pair.lowerBound, pair.lowerBound + 1) }
            == .recordsOutOfOrder(.groupEntries))
    }

    @Test func `an unknown kind, verdict, direction, family or flag in a record is refused`() {
        let patch = Patch()
        let never = patch.entries(scope: patch.codingScope, list: 0)
        let name = patch.record(.nameEntries, never.names.lowerBound)
        let address = patch.record(.addressEntries, never.addresses.lowerBound)
        let group = patch.record(.groupEntries, never.groups.lowerBound)
        #expect(Patch.sealed { $0.set8($0.record(.actors, 0), 9) } == .unknownValue(.actors))
        #expect(Patch.sealed { $0.set8(name + 4, 3) } == .unknownValue(.nameEntries))
        #expect(Patch.sealed { $0.set8(name + 5, 0) } == .unknownValue(.nameEntries))
        #expect(Patch.sealed { $0.set8(name + 6, 3) } == .unknownValue(.nameEntries))
        #expect(Patch.sealed { $0.set8(name + 7, $0.u8(name + 7) | 0x20) } == .unknownValue(.nameEntries))
        #expect(Patch.sealed { $0.set8(name + 7, $0.u8(name + 7) | 0x80) } == .unknownValue(.nameEntries))
        #expect(Patch.sealed { $0.set8(address, 5) } == .unknownValue(.addressEntries))
        #expect(Patch.sealed { $0.set8(group + 4, 0) } == .unknownValue(.groupEntries))
        #expect(Patch.sealed { $0.set8($0.record(.services, 0) + 8, 0x80) } == .unknownValue(.services))
        #expect(Patch.sealed { $0.set8($0.record(.services, 0) + 9, 5) } == .unknownValue(.services))
        #expect(Patch.sealed { $0.set8($0.record(.classes, 0), 3) } == .unknownValue(.classes))
        #expect(Patch.sealed { $0.set8($0.record(.classes, 0) + 1, 0x80) } == .unknownValue(.classes))
        #expect(Patch.sealed { $0.set8($0.record(.scopes, 0) + 4, 0x80) } == .unknownValue(.scopes))
        #expect(Patch.sealed { $0.set8($0.record(.scopes, 0) + 5, 5) } == .unknownValue(.scopes))
        #expect(Patch.sealed { $0.set8($0.record(.scopes, 0) + 6, 0) } == .unknownValue(.scopes))
        #expect(Patch.sealed { $0.set8($0.record(.rules, 0) + 16, 5) } == .unknownValue(.rules))
        #expect(Patch.sealed { $0.set8($0.record(.rules, 0) + 18, 10) } == .unknownValue(.rules))
        #expect(Patch.sealed { $0.set8($0.record(.grants, 0) + 17, 3) } == .unknownValue(.grants))
        #expect(Patch.sealed { $0.set8($0.record(.grants, 0) + 19, 3) } == .unknownValue(.grants))
        #expect(Patch.sealed { $0.set8($0.record(.sessions, 0) + 16, 3) } == .unknownValue(.sessions))
        #expect(Patch.sealed { $0.set8($0.record(.sessions, 0) + 20, 3) } == .unknownValue(.sessions))
        #expect(Patch.sealed { $0.set8($0.record(.sessions, 0) + 21, 4) } == .unknownValue(.sessions))
        #expect(Patch.sealed { $0.set8($0.record(.knownNames, 0) + 4, 4) } == .unknownValue(.knownNames))
        #expect(Patch.sealed { $0.set8($0.record(.knownNames, 0) + 4, 0) } == .unknownValue(.knownNames))
        #expect(Patch.sealed { $0.set8($0.record(.knownAddresses, 0) + 4, 5) } == .unknownValue(.knownAddresses))
    }

    @Test func `a padding byte, or a field a record's kind does not use, must be zero`() throws {
        let patch = Patch()
        let agent = try #require(patch.actor(kind: 1))
        let system = try #require(patch.actor(kind: 3))
        let never = patch.entries(scope: patch.codingScope, list: 0)
        let name = patch.record(.nameEntries, never.names.lowerBound)
        let address = patch.record(.addressEntries, never.addresses.lowerBound)
        #expect(Patch.sealed { $0.set8($0.record(.actors, 0) + 1, 1) } == .paddingNotZero(.actors))
        #expect(Patch.sealed { $0.set32($0.record(.actors, agent) + 8, 1) } == .paddingNotZero(.actors))
        #expect(Patch.sealed { $0.set32($0.record(.actors, system) + 4, 1) } == .paddingNotZero(.actors))
        // An entry with no ports whose port fields are not zero.
        #expect(Patch.sealed { $0.set16(name + 10, 1) } == .paddingNotZero(.nameEntries))
        #expect(Patch.sealed { $0.set8(address + 5, 1) } == .paddingNotZero(.addressEntries))
        #expect(Patch.sealed { $0.set8(address + 10, 1) } == .paddingNotZero(.addressEntries))
        #expect(Patch.sealed { $0.set8($0.record(.services, 0) + 10, 1) } == .paddingNotZero(.services))
        #expect(Patch.sealed { $0.set8($0.record(.services, 0) + 26, 1) } == .paddingNotZero(.services))
        #expect(Patch.sealed { $0.set8($0.record(.classes, 0) + 2, 4) } == .paddingNotZero(.classes))
        #expect(Patch.sealed { $0.set8($0.record(.classes, 0) + 20, 1) } == .paddingNotZero(.classes))
        #expect(Patch.sealed { $0.set8($0.record(.scopes, 0) + 7, 1) } == .paddingNotZero(.scopes))
        #expect(Patch.sealed { $0.set8($0.record(.rules, 0) + 50, 1) } == .paddingNotZero(.rules))
        #expect(Patch.sealed { $0.set8($0.record(.grants, 0) + 21, 1) } == .paddingNotZero(.grants))
        #expect(Patch.sealed { $0.set8($0.record(.grants, 0) + 60, 1) } == .paddingNotZero(.grants))
        #expect(Patch.sealed { $0.set8($0.record(.sessions, 0) + 17, 1) } == .paddingNotZero(.sessions))
        #expect(Patch.sealed { $0.set8($0.record(.sessions, 0) + 127, 1) } == .paddingNotZero(.sessions))
        #expect(Patch.sealed { $0.set8($0.record(.knownNames, 0) + 5, 1) } == .paddingNotZero(.knownNames))
        #expect(Patch.sealed { $0.set8($0.record(.knownNames, 0) + 7, 1) } == .paddingNotZero(.knownNames))
        #expect(Patch.sealed { $0.set8($0.record(.knownAddresses, 0) + 7, 1) } == .paddingNotZero(.knownAddresses))
        #expect(Patch.sealed { $0.set8($0.record(.usualUpload, 0) + 4, 1) } == .paddingNotZero(.usualUpload))
    }

    @Test func `a reference to nothing, or to a string, actor or service of the wrong kind or form, is refused`()
        throws
    {
        let patch = Patch()
        let never = patch.entries(scope: patch.codingScope, list: 0)
        try #require(never.names.count == 1)
        let name = patch.record(.nameEntries, never.names.lowerBound)
        let agentKey = try #require(patch.place(of: .agentKey, "example-agent"))
        let observedOnly = try #require(patch.place(of: .name, "build_cache.example"))
        let app = try #require(patch.actor(kind: 2))
        #expect(Patch.sealed { $0.set32(name, 0xFFFF_FFF0) } == .referenceNotValid(.nameEntries))
        #expect(Patch.sealed { $0.set32(name, UInt32(agentKey)) } == .referenceNotValid(.nameEntries))
        #expect(Patch.sealed { $0.set32(name, UInt32(observedOnly)) } == .referenceNotValid(.nameEntries))
        #expect(Patch.sealed { $0.set32($0.record(.actors, 0) + 4, 0xFFFF) } == .referenceNotValid(.actors))
        #expect(Patch.sealed { $0.set32($0.record(.services, 0) + 4, 0xFFFF) } == .referenceNotValid(.services))
        #expect(Patch.sealed { $0.set32($0.record(.classes, 0) + 4, 0xFFFF) } == .referenceNotValid(.classes))
        let lastScope = patch.section(.scopes).count - 1
        #expect(Patch.sealed { $0.set32($0.record(.scopes, lastScope), 0xFFFF) } == .referenceNotValid(.scopes))
        // A rule that names a session whose agent is an app.
        let sessionRule = try #require((0 ..< patch.section(.rules).count)
            .first { patch.u8(patch.record(.rules, $0) + 16) == 1 })
        #expect(Patch.sealed { $0.set32($0.record(.rules, sessionRule) + 20, UInt32(app)) }
            == .referenceNotValid(.rules))
        // A service or a name that is the last of its actor and kind, so a larger reference keeps the order.
        let knownCount = patch.section(.knownNames).count
        func known(_ index: Int) -> (actor: UInt32, kind: UInt8) {
            (patch.u32(patch.record(.knownNames, index)), patch.u8(patch.record(.knownNames, index) + 4))
        }
        let lastOfKind = try #require((0 ..< knownCount).first { index in
            index == knownCount - 1 || known(index + 1) != known(index)
        })
        #expect(Patch.sealed { $0.set32($0.record(.knownNames, lastOfKind) + 8, 0xFFFF) }
            == .referenceNotValid(.knownNames))
        let lastPaused = patch.section(.paused).count - 1
        #expect(Patch.sealed { $0.set32($0.record(.paused, lastPaused), 0xFFFF) } == .referenceNotValid(.paused))
        let lastUpload = patch.section(.usualUpload).count - 1
        #expect(Patch.sealed { $0.set32($0.record(.usualUpload, lastUpload), 0xFFFF) }
            == .referenceNotValid(.usualUpload))
        // A key of another kind: a category entry that names an agent's key, a service whose category is a
        // service's key. Every kind of key passes the same byte rule, so only the kind tells them apart.
        try #require(never.groups.count == 1)
        #expect(Patch.sealed { $0.set32($0.record(.groupEntries, never.groups.lowerBound), UInt32(agentKey)) }
            == .referenceNotValid(.groupEntries))
        let serviceKey = try #require(patch.place(of: .serviceKey, "example-docs"))
        #expect(Patch.sealed { $0.set32($0.record(.services, 0) + 4, UInt32(serviceKey)) }
            == .referenceNotValid(.services))
    }

    @Test func `a reference one past the last actor or string, or a registrable domain of one label, is refused`()
        throws
    {
        let patch = Patch()
        let knownCount = patch.section(.knownNames).count
        func known(_ index: Int) -> (actor: UInt32, kind: UInt8) {
            (patch.u32(patch.record(.knownNames, index)), patch.u8(patch.record(.knownNames, index) + 4))
        }
        let lastOfKind = try #require((0 ..< knownCount).first { index in
            index == knownCount - 1 || known(index + 1) != known(index)
        })
        let lastPaused = patch.section(.paused).count - 1
        // The first place past the end: one more than the last actor, one more than the last string.
        let actorCount = UInt32(patch.section(.actors).count)
        #expect(Patch.sealed { $0.set32($0.record(.paused, lastPaused), actorCount) } == .referenceNotValid(.paused))
        let stringCount = UInt32(patch.strings.count)
        #expect(Patch.sealed { $0.set32($0.record(.knownNames, lastOfKind) + 8, stringCount) }
            == .referenceNotValid(.knownNames))
        // A registrable domain of one label: every registrable domain is a public suffix and one label more.
        let localhost = try UInt32(#require(patch.place(of: .name, "localhost")))
        let host = try #require((0 ..< knownCount).first { patch.u32(patch.record(.knownNames, $0) + 8) == localhost })
        try #require(patch.u8(patch.record(.knownNames, host) + 4) == TableKnownName.Kind.host.rawValue)
        let domain = TableKnownName.Kind.registrableDomain.rawValue
        #expect(Patch.sealed { $0.set8($0.record(.knownNames, host) + 4, domain) } == .referenceNotValid(.knownNames))
    }

    @Test func `an actor no record refers to is refused`() throws {
        // An app that only the pause list names, then its pause taken out.
        let app = try AppSignature(team: "EXAMPLETM8", signingIdentifier: "com.example.paused")
        var policy = TableFixture.policy
        policy.paused.actors.append(.app(signature: app))
        var patch = try Patch(TableEncoder.encode(TableFixture.compiler.compile(policy)))
        let team = try #require(patch.place(of: .team, "EXAMPLETM8"))
        let actor = try #require((0 ..< patch.section(.actors).count).first {
            patch.u32(patch.record(.actors, $0) + 4) == UInt32(team)
        })
        let paused = try #require((0 ..< patch.section(.paused).count).first {
            patch.u32(patch.record(.paused, $0)) == UInt32(actor)
        })
        #expect(patch.refusal == nil)
        patch.remove(.paused, record: paused)
        #expect(patch.refusal == .notReferenced(.actors))
    }

    @Test func `a service no class record refers to is refused`() throws {
        var patch = Patch()
        let paste = try #require(patch.place(of: .name, "paste.example"))
        let record = try #require((0 ..< patch.section(.classes).count).first {
            patch.u8(patch.record(.classes, $0)) == 1 && patch.u32(patch.record(.classes, $0) + 8) == UInt32(paste)
        })
        patch.remove(.classes, record: record)
        #expect(patch.refusal == .notReferenced(.services))
    }
}
