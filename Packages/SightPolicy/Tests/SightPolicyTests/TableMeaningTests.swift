// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What a table means while the public suffix list is not known (policy-engine §8.2), read from its records alone by
/// `TableReference`: a Note or Hold domain entry, and a Note or Hold category or service entry through a class domain,
/// is only a floor for a name under the domain, never an answer ahead of a later Stop; only a Stop, or the exact name,
/// decides. The review's two smallest cases come first.
@Suite("Decision table: what it means while the suffix list is not known")
struct TableMeaningTests {
    /// Classes made by hand, with own domains, and the list not known. A knowledge base that was read gives such
    /// classes too (policy-engine §8.2), and `SuffixListNotKnownTests` goes from its file to a verdict. What the cases
    /// here hold is what the table means, not what the compiler is fed.
    static let unknownList = PolicyCompiler(
        registry: TableFixture.emptyRegistry,
        classes: TableFixture.classes,
        suffixes: .notRead
    )

    static let knownList = PolicyCompiler(
        registry: TableFixture.emptyRegistry,
        classes: TableFixture.classes,
        suffixes: TableFixture.suffixes
    )

    static func scope(
        never: [ScopeEntry] = [],
        alwaysAsk: [ScopeEntry] = [],
        mayReach: [ScopeEntry] = [],
        onNew: OnNew
    ) -> Scope {
        var scope = CompileCase.scope(1, mayReach: mayReach, never: never)
        scope.alwaysAsk = alwaysAsk
        scope.onNew = onNew
        return scope
    }

    static func verdict(_ table: DecisionTable, _ name: String) -> Verdict {
        TableReference(table).verdict(.init(actor: Fixture.agentActor, destination: Fixture.named(name)))
    }

    static func verdict(_ table: DecisionTable, at address: InternetAddress) -> Verdict {
        TableReference(table).verdict(.init(actor: Fixture.agentActor, destination: Fixture.at(address)))
    }

    @Test func `a Hold rule on a domain is only a floor for a name under it, so a later Never entry still stops`()
        throws
    {
        // The review's first case: Never on the host evil.co.uk and On new Stop, and a Hold rule on co.uk.
        let scope = Self.scope(never: [ScopeEntry(.host(Fixture.domain("evil.co.uk")))], onNew: .stop)
        let rule = Rule(
            id: TableFixture.ruleID(1),
            subject: .actor(Fixture.agentActor),
            destination: ScopeEntry(.domain(Fixture.domain("co.uk"))),
            verdict: .hold
        )
        let table = try Self.unknownList.compile(CompileCase.policy(scopes: [scope], rules: [rule]))
        #expect(table.header.suffixListNotKnown)
        #expect(Self.verdict(table, "evil.co.uk") == .stop)
        #expect(Self.verdict(table, "anyone.co.uk") == .stop)
        // The domain's own name still decides.
        #expect(Self.verdict(table, "co.uk") == .hold)
    }

    @Test func `an Always ask domain is only a floor for a name under it, so On new Stop still stops`() throws {
        // The review's second case: Always ask on co.uk with On new Stop.
        let ask = [ScopeEntry(.domain(Fixture.domain("co.uk")))]
        let stopping = try Self.unknownList.compile(CompileCase.policy(scopes: [Self.scope(
            alwaysAsk: ask,
            onNew: .stop
        )]))
        #expect(Self.verdict(stopping, "anyone.co.uk") == .stop)
        #expect(Self.verdict(stopping, "co.uk") == .hold)
        // A floor still raises a verdict: with On new Note, a name under the domain is held.
        let noting = try Self.unknownList.compile(CompileCase.policy(scopes: [Self.scope(
            alwaysAsk: ask,
            onNew: .note
        )]))
        #expect(Self.verdict(noting, "anyone.co.uk") == .hold)
        // A name the entry does not cover gets the setting for something new.
        #expect(Self.verdict(stopping, "other.example") == .stop)
        #expect(Self.verdict(noting, "other.example") == .note)
    }

    @Test func `with the suffix list known, a Hold domain decides for a name under it`() throws {
        let ask = [ScopeEntry(.domain(Fixture.domain("shop.example")))]
        let table = try Self.knownList.compile(CompileCase.policy(scopes: [Self.scope(alwaysAsk: ask, onNew: .stop)]))
        #expect(!table.header.suffixListNotKnown)
        #expect(Self.verdict(table, "cart.shop.example") == .hold)
        #expect(table.nameEntries.allSatisfy { !$0.terms.underDomainUnconfirmed })
    }

    @Test func `a category entry that holds is only a floor through a class domain, and a block still decides`()
        throws
    {
        let ask = [ScopeEntry(.category(.codeHosting))]
        let unknown = try Self.unknownList.compile(CompileCase.policy(scopes: [Self.scope(
            alwaysAsk: ask,
            onNew: .stop
        )]))
        #expect(Self.verdict(unknown, "git.code.example") == .stop)
        #expect(Self.verdict(unknown, "code.example") == .hold)
        #expect(Self.verdict(unknown, at: Address.v4("198.51.100.7")) == .hold)
        let known = try Self.knownList.compile(CompileCase.policy(scopes: [Self.scope(alwaysAsk: ask, onNew: .stop)]))
        #expect(Self.verdict(known, "git.code.example") == .hold)
    }

    @Test func `a service or category entry that passes matches a class domain only exactly`() throws {
        let allow = try [ScopeEntry(.service(ServiceKey("example-code-host")))]
        let unknown = try Self.unknownList.compile(CompileCase.policy(scopes: [Self.scope(
            mayReach: allow,
            onNew: .stop
        )]))
        #expect(Self.verdict(unknown, "git.code.example") == .stop)
        #expect(Self.verdict(unknown, "code.example") == .pass)
        #expect(Self.verdict(unknown, at: Address.v4("198.51.100.7")) == .pass)
        let known = try Self.knownList.compile(CompileCase.policy(scopes: [Self.scope(mayReach: allow, onNew: .stop)]))
        #expect(Self.verdict(known, "git.code.example") == .pass)
    }

    @Test func `a Never domain still stops every name under it`() throws {
        let never = [ScopeEntry(.domain(Fixture.domain("co.uk")))]
        let table = try Self.unknownList.compile(CompileCase.policy(scopes: [Self.scope(never: never, onNew: .note)]))
        #expect(Self.verdict(table, "anyone.co.uk") == .stop)
        #expect(Self.verdict(table, "co.uk") == .stop)
    }

    @Test func `bit 4 is set exactly on domain, category and service entries while the list is not known`() throws {
        var compiled = try Self.unknownList.compile(TableFixture.policy)
        for list in [false, true] {
            #expect(compiled.header.suffixListNotKnown == !list)
            for entry in compiled.nameEntries {
                #expect(entry.terms.underDomainUnconfirmed == (!list && entry.kind == .domain))
            }
            #expect(compiled.addressEntries.allSatisfy { !$0.terms.underDomainUnconfirmed })
            for entry in compiled.groupEntries {
                #expect(entry.terms.underDomainUnconfirmed == (!list && entry.kind != .anywhere))
            }
            #expect(compiled.nameEntries.contains { $0.kind == .domain })
            #expect(compiled.groupEntries.contains { $0.kind == .category })
            compiled = try Self.knownList.compile(TableFixture.policy)
        }
        // And the decoder refuses a bit 4 that the entry's kind and the header do not call for.
        let unknownBytes = try TableEncoder.encode(Self.unknownList.compile(TableFixture.policy))
        var patch = Patch(unknownBytes)
        let domain = try #require((0 ..< patch.section(.nameEntries).count).first {
            patch.u8(patch.record(.nameEntries, $0) + 4) == TableNameEntry.Kind.domain.rawValue
        })
        patch.set8(patch.record(.nameEntries, domain) + 7, patch.u8(patch.record(.nameEntries, domain) + 7) & ~0x10)
        patch.seal()
        #expect(patch.refusal == .entryNotOfItsList(.nameEntries))
        let knownPatch = Patch()
        let host = try #require((0 ..< knownPatch.section(.nameEntries).count).first {
            knownPatch.u8(knownPatch.record(.nameEntries, $0) + 4) == TableNameEntry.Kind.host.rawValue
        })
        #expect(Patch.sealed { $0.set8(
            $0.record(.nameEntries, host) + 7,
            $0.u8($0.record(.nameEntries, host) + 7) | 0x10
        ) }
            == .entryNotOfItsList(.nameEntries))
        let category = try #require((0 ..< knownPatch.section(.groupEntries).count).first {
            knownPatch.u8(knownPatch.record(.groupEntries, $0) + 4) == TableGroupEntry.Kind.category.rawValue
        })
        #expect(Patch.sealed { patch in
            let flags = patch.record(.groupEntries, category) + 7
            patch.set8(flags, patch.u8(flags) | 0x10)
        } == .entryNotOfItsList(.groupEntries))
    }

    /// Without bit 4, a May reach on a category would let through every name under its services' domains.
    @Test func `the decoder refuses a category or a service entry without bit 4 while the list is not known`() throws {
        let whole = try Patch(TableEncoder.encode(Self.unknownList.compile(TableFixture.policy)))
        #expect(whole.refusal == nil)
        var refused: Set<TableGroupEntry.Kind> = []
        for place in 0 ..< whole.section(.groupEntries).count {
            let record = whole.record(.groupEntries, place)
            let kind = try #require(TableGroupEntry.Kind(rawValue: whole.u8(record + 4)))
            guard kind != .anywhere else { continue }
            var patch = whole
            patch.set8(record + 7, whole.u8(record + 7) & ~0x10)
            patch.seal()
            #expect(patch.refusal == .entryNotOfItsList(.groupEntries), "entry \(place)")
            refused.insert(kind)
        }
        #expect(refused == [.category, .service])
    }
}
