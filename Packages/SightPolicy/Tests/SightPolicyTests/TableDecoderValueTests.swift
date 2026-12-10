// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// The decoder's refusals of values inside records that break the model's rules: blocks and addresses out of their
/// one form, ports, entries not of their list, counts that do not add up, scopes, grants and sessions out of their
/// form, repeated identifiers, and the backstop that bytes must be what encoding gives.
@Suite("Table decoder: refusals of values")
struct TableDecoderValueTests {
    @Test func `a block with bits past its length, or not in its one form, is refused`() throws {
        let patch = Patch()
        let never = patch.entries(scope: patch.codingScope, list: 0)
        let block = patch.record(.addressEntries, never.addresses.lowerBound) // 203.0.113.0/24
        #expect(Patch.sealed { $0.set8(block + 12 + 3, 1) } == .addressNotValid(.addressEntries))
        #expect(Patch.sealed { $0.set8(block + 12 + 4, 1) } == .addressNotValid(.addressEntries))
        #expect(Patch.sealed { $0.set8(block + 1, 33) } == .addressNotValid(.addressEntries))
        // The same block written as the IPv6 block it maps: ::ffff:203.0.113.0/120.
        #expect(Patch.sealed { patch in
            patch.set8(block, 6)
            patch.set8(block + 1, 120)
            patch.bytes.replaceSubrange(
                block + 12 ..< block + 28,
                with: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xFF, 0xFF, 203, 0, 113, 0]
            )
        } == .addressNotValid(.addressEntries))
        let classBlock = try #require((0 ..< patch.section(.classes).count)
            .first { patch.u8(patch.record(.classes, $0)) == 2 })
        #expect(Patch.sealed { $0.set8($0.record(.classes, classBlock) + 27, 1) } == .addressNotValid(.classes))
    }

    @Test func `an address written as an IPv4-mapped IPv6 address is refused`() throws {
        let patch = Patch()
        let grant = try #require((0 ..< patch.section(.grants).count).first {
            patch.u8(patch.record(.grants, $0) + 19) == 2 && patch.u8(patch.record(.grants, $0) + 20) == 4
        })
        #expect(Patch.sealed { patch in
            let start = patch.record(.grants, grant)
            let ipv4 = Array(patch.bytes[start + 64 ..< start + 68])
            patch.set8(start + 20, 6)
            patch.bytes.replaceSubrange(
                start + 64 ..< start + 80,
                with: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xFF, 0xFF] + ipv4
            )
        } == .addressNotValid(.grants))
        let known = try #require((0 ..< patch.section(.knownAddresses).count).first {
            patch.u8(patch.record(.knownAddresses, $0) + 4) == 4
        })
        #expect(Patch.sealed { patch in
            let start = patch.record(.knownAddresses, known)
            let ipv4 = Array(patch.bytes[start + 8 ..< start + 12])
            patch.set8(start + 4, 6)
            patch.bytes.replaceSubrange(
                start + 8 ..< start + 24,
                with: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xFF, 0xFF] + ipv4
            )
        } == .addressNotValid(.knownAddresses))
    }

    @Test func `a port range whose lowest port is above its highest is refused`() throws {
        let patch = Patch()
        let never = patch.entries(scope: patch.codingScope, list: 0)
        let block = patch.record(.addressEntries, never.addresses.lowerBound) // ports 1 to 1023
        #expect(Patch.sealed { $0.set16(block + 6, 2000) } == .portsNotValid(.addressEntries))
        let service = try #require((0 ..< patch.section(.services).count)
            .first { patch.u8(patch.record(.services, $0) + 9) > 0 })
        #expect(Patch.sealed { $0.set16($0.record(.services, service) + 12, 0xFFFF) } == .portsNotValid(.services))
    }

    @Test func `an entry whose verdict or matching is not its list's or rule's is refused`() {
        let patch = Patch()
        let never = patch.entries(scope: patch.codingScope, list: 0)
        let mayReach = patch.entries(scope: patch.codingScope, list: 2)
        let name = patch.record(.nameEntries, never.names.lowerBound)
        let allowed = patch.record(.nameEntries, mayReach.names.lowerBound)
        #expect(Patch.sealed { $0.set8(name + 5, Verdict.hold.tableCode) } == .entryNotOfItsList(.nameEntries))
        #expect(Patch.sealed { $0.set8(name + 7, $0.u8(name + 7) & ~2) } == .entryNotOfItsList(.nameEntries))
        #expect(Patch.sealed { $0.set8(allowed + 7, $0.u8(allowed + 7) | 8) } == .entryNotOfItsList(.nameEntries))
        #expect(Patch.sealed { patch in
            patch.set8(allowed + 5, Verdict.stop.tableCode)
            patch.set8(allowed + 7, patch.u8(allowed + 7) | 0x0E)
        } == .entryNotOfItsList(.nameEntries))
    }

    @Test func `entry counts that do not add up to the entry sections are refused`() {
        let patch = Patch()
        let scope = patch.record(.scopes, patch.codingScope)
        #expect(Patch.sealed { $0.set32(scope + 40, $0.u32(scope + 40) + 1) } == .entryCountsWrong)
        #expect(Patch.sealed { $0.set32(scope + 64, $0.u32(scope + 64) - 1) } == .entryCountsWrong)
        // Too few, not only too many, in each entry section.
        #expect(Patch.sealed { $0.set32(scope + 44, $0.u32(scope + 44) - 1) } == .entryCountsWrong)
        #expect(Patch.sealed { $0.set32(scope + 48, $0.u32(scope + 48) - 1) } == .entryCountsWrong)
        #expect(Patch.sealed { $0.set32($0.record(.rules, 0) + 60, 0xFFFF_FFFF) } == .entryCountsWrong)
    }

    @Test func `a project scope not owned by an agent, or a registry scope out of its form, is refused`() throws {
        let patch = Patch()
        let app = try #require(patch.actor(kind: 2))
        let appScope = try #require(patch.scope { patch.u32($0) == UInt32(app) })
        #expect(Patch.sealed { patch in
            let start = patch.record(.scopes, appScope)
            patch.set8(start + 4, patch.u8(start + 4) | 1)
            patch.set8(start + 24, 7)
        } == .scopeNotValid)
        let registry = try #require(patch.scope { patch.u8($0 + 4) & 2 != 0 })
        #expect(Patch.sealed { $0.set8($0.record(.scopes, registry) + 8, 1) } == .scopeNotValid)
        #expect(Patch.sealed { $0.set8($0.record(.scopes, registry) + 6, PresetKey.trusted.tableCode) }
            == .scopeNotValid)
        let system = try #require(patch.actor(kind: 3))
        let systemScope = try #require(patch.scope { patch.u32($0) == UInt32(system) })
        #expect(Patch.sealed { $0.set8($0.record(.scopes, systemScope) + 4, 2) } == .scopeNotValid)
        // A registry default in every other way, owned by an app or by macOS.
        for owner in [app, system] {
            #expect(Patch.sealed { $0.set32($0.record(.scopes, registry), UInt32(owner)) } == .scopeNotValid)
        }
    }

    @Test func `a rule whose entries are not what its destination names is refused`() throws {
        let patch = Patch()
        func rule(target: TableTarget) throws -> Int {
            try #require((0 ..< patch.section(.rules).count).first {
                patch.u8(patch.record(.rules, $0) + 18) == target.rawValue
            })
        }
        // Each target changed to another of the same narrowness, so the rules stay in order.
        let changes: [(TableTarget, TableTarget)] = [
            (.address, .host), (.domain, .range), (.range, .domain), (.service, .category),
            (.ownModelProvider, .connectedServices), (.anywhere, .connectedServices),
        ]
        for (from, to) in changes {
            let place = try rule(target: from)
            #expect(
                Patch.sealed { $0.set8($0.record(.rules, place) + 18, to.rawValue) } == .ruleNotOfItsTarget,
                "\(from) as \(to)"
            )
        }
        // An address rule whose block is shorter than one address.
        let addressRule = try rule(target: .address)
        let lists = (0 ..< patch.section(.scopes).count).flatMap { scope in
            (0 ..< 3).map { patch.entries(scope: scope, list: $0) }
        }
        let earlier = (0 ..< addressRule).reduce(lists.reduce(0) { $0 + $1.addresses.count }) {
            $0 + Int(patch.u32(patch.record(.rules, $1) + 56))
        }
        #expect(Patch.sealed { patch in
            let entry = patch.record(.addressEntries, earlier)
            patch.set8(entry + 1, 24)
            patch.set8(entry + 12 + 3, 0)
        } == .ruleNotOfItsTarget)
        // The model provider's hosts with two directions.
        let model = try rule(target: .ownModelProvider)
        let names = lists.reduce(0) { $0 + $1.names.count }
            + (0 ..< model).reduce(0) { $0 + Int(patch.u32(patch.record(.rules, $1) + 28)) }
        try #require(patch.u32(patch.record(.rules, model) + 28) == 2)
        #expect(Patch.sealed { $0.set8($0.record(.nameEntries, names + 1) + 6, Direction.inbound.tableCode) }
            == .ruleNotOfItsTarget)
    }

    @Test func `a session listing itself or one session twice, or some left out with fewer than four, is refused`(
    )
        throws
    {
        let patch = Patch()
        func session(pid: Int32) throws -> Int {
            try #require((0 ..< patch.section(.sessions).count).first {
                Int32(bitPattern: patch.u32(patch.record(.sessions, $0) + 4)) == pid
            })
        }
        let nested = try patch.record(.sessions, session(pid: 77))
        #expect(Patch.sealed { patch in
            patch.bytes.replaceSubrange(nested + 48 ..< nested + 68, with: patch.bytes[nested ..< nested + 20])
        } == .sessionNotValid)
        let cut = try patch.record(.sessions, session(pid: 78))
        try #require(patch.u8(cut + 22) == 2)
        #expect(Patch.sealed { patch in
            patch.bytes.replaceSubrange(cut + 68 ..< cut + 88, with: patch.bytes[cut + 48 ..< cut + 68])
        } == .sessionNotValid)
        #expect(Patch.sealed { $0.set32(cut + 24, 3) } == .sessionNotValid)
        // A full chain may say sessions were left out.
        let full = try patch.record(.sessions, session(pid: 79))
        #expect(patch.u8(full + 22) == 4 && patch.u32(full + 24) == 2 && patch.refusal == nil)
        #expect(Patch.sealed { $0.set32(full + 24, 7) } == nil)
    }

    @Test func `an entry that lets flows through on a domain while the suffix list is not known is refused`() throws {
        let compiler = PolicyCompiler(
            registry: TableFixture.registry,
            classes: TableFixture.classes,
            suffixes: .notRead
        )
        var patch = try Patch(TableEncoder.encode(compiler.compile(TableFixture.policy)))
        #expect(patch.refusal == nil)
        let place = try UInt32(#require(patch.place(of: .name, "example.co.uk")))
        let entry = try #require((0 ..< patch.section(.nameEntries).count).first {
            patch.u32(patch.record(.nameEntries, $0)) == place
        })
        let start = patch.record(.nameEntries, entry)
        try #require(patch.u8(start + 4) == TableNameEntry.Kind.host.rawValue && patch.u8(start + 5) == 1)
        // A domain, with bit 4 as a domain takes it while the list is not known.
        patch.set8(start + 4, TableNameEntry.Kind.domain.rawValue)
        patch.set8(start + 7, patch.u8(start + 7) | 0x10)
        patch.seal()
        #expect(patch.refusal == .passingDomainWithSuffixListNotKnown)
    }

    @Test func `a grant that does not end after it starts, lasts over a day or names no session for one is refused`()
        throws
    {
        let patch = Patch()
        let start = patch.record(.grants, 0) // The session grant, first.
        try #require(patch.u8(start + 16) == 1)
        #expect(Patch.sealed { $0.bytes.replaceSubrange(
            start + 48 ..< start + 56,
            with: $0.bytes[start + 40 ..< start + 48]
        ) }
            == .grantNotValid)
        #expect(Patch.sealed { patch in
            let issued = (0 ..< 8).reduce(UInt64(0)) { $0 | UInt64(patch.bytes[start + 40 + $1]) << UInt64($1 * 8) }
            patch.set64(start + 48, issued + UInt64(Grant.longest) + 1)
        } == .grantNotValid)
        // A session grant whose subject is turned into the session's agent.
        #expect(Patch.sealed { patch in
            patch.set8(start + 16, 2)
            patch.set8(start + 18, 0)
            patch.set32(start + 28, 0)
            patch.set64(start + 32, 0)
        } == .grantNotValid)
    }

    @Test func `a session that lists more than four enclosing sessions is refused`() {
        #expect(Patch.sealed { $0.set8($0.record(.sessions, 0) + 22, 5) } == .sessionNotValid)
        #expect(Patch.sealed { $0.set8($0.record(.sessions, 0) + 22, 0xFF) } == .sessionNotValid)
    }

    @Test func `two scopes, rules or grants with one identifier are refused`() throws {
        let patch = Patch()
        let scopes = (0 ..< patch.section(.scopes).count).filter { patch.u8(patch.record(.scopes, $0) + 4) & 2 == 0 }
        try #require(scopes.count >= 2)
        #expect(Patch.sealed { patch in
            let from = patch.record(.scopes, scopes[0]) + 8
            let to = patch.record(.scopes, scopes[1]) + 8
            patch.bytes.replaceSubrange(to ..< to + 16, with: patch.bytes[from ..< from + 16])
        } == .repeatedIdentifier(.scopes))
        #expect(Patch.sealed { patch in
            let from = patch.record(.rules, 0)
            let to = patch.record(.rules, 1)
            patch.bytes.replaceSubrange(to ..< to + 16, with: patch.bytes[from ..< from + 16])
        } == .repeatedIdentifier(.rules))
        #expect(Patch.sealed { patch in
            let from = patch.record(.grants, 0)
            let to = patch.record(.grants, 1)
            patch.bytes.replaceSubrange(to ..< to + 16, with: patch.bytes[from ..< from + 16])
        } == .repeatedIdentifier(.grants))
    }

    @Test func `bytes that pass every rule but are not what encoding gives are refused, as a backstop`() throws {
        var other = TableFixture.bytes
        other[other.count - 1] ^= 1
        #expect(throws: TableRefusal.notCanonical) {
            try TableDecoder.requireCanonical(TableFixture.table, bytes: other)
        }
        try TableDecoder.requireCanonical(TableFixture.table, bytes: TableFixture.bytes)
    }
}
