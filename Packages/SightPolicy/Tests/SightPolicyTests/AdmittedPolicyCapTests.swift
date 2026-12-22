// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
import SightPolicy
import Testing

/// The policy's shares of the table's sections and of its 4 MiB, where the policy is saved (M3-22). Like
/// `AdmittedPolicyTests`, it imports the package as the app does.
@Suite("Admitted policy: the table's sections")
struct AdmittedPolicyCapTests {
    /// Policies that need a number of records of one section and few of any other.
    struct Section {
        let section: TableSection
        let limit: Int
        let policy: (Int) -> Policy

        init(_ section: TableSection, _ limit: Int, _ policy: @escaping (Int) -> Policy) {
            self.section = section
            self.limit = limit
            self.policy = policy
        }
    }

    /// That many scopes, shared out between agents: one default scope each first, then project by project.
    static func scopes(_ count: Int, owners: Int) -> Policy {
        CompileCase.policy(scopes: (0 ..< count).map { place in
            let project = place / owners
            return try! CompileCase.scope(
                place,
                owner: .agent(key: AgentKey(rawValue: "c\(place % owners)")),
                project: project == 0 ? nil : ProjectID(rawValue: Fixture.id(0x90000 + project))
            )
        })
    }

    static func rules(_ count: Int) -> Policy {
        CompileCase.policy(rules: (0 ..< count).map {
            Rule(id: TableFixture.ruleID($0), subject: .everyone, destination: ScopeEntry(.anywhere), verdict: .note)
        })
    }

    static func grants(_ count: Int) -> Policy {
        CompileCase.policy(grants: (0 ..< count).map {
            try! .forSession(
                id: TableFixture.grantID($0),
                root: Fixture.root,
                destination: .address(Fixture.documentationAddress),
                issued: TableFixture.issued
            )
        })
    }

    /// One Never list of entries on one target, each with a port or a direction of its own.
    static func entries(_ count: Int, _ target: ScopeEntry.Target) -> Policy {
        CompileCase.policy(scopes: [CompileCase.scope(1, never: (0 ..< count).map { place in
            ScopeEntry(
                target,
                ports: PortRange(UInt16(place % 65536)),
                direction: place < 65536 ? .outbound : .inbound
            )
        })])
    }

    @Test func `a policy is refused one record past its share of a section, with the count and the limit`() {
        let host = ScopeEntry.Target.host(Fixture.domain("h.example"))
        let sections = [
            Section(.actors, 384) { Self.scopes($0, owners: $0) },
            Section(.scopes, 3840) { Self.scopes($0, owners: 384) },
            Section(.nameEntries, 126_976) { Self.entries($0, host) },
            Section(.groupEntries, 130_304) { Self.entries($0, .anywhere) },
            Section(.rules, 4096, Self.rules),
            Section(.grants, 4096, Self.grants),
        ]
        for item in sections {
            let (section, limit) = (item.section, item.limit)
            #expect(TableBudget.mostInPolicy(section) == limit)
            #expect(AdmittedPolicyTests.refusal(item.policy(limit)) == nil, "\(section)")
            #expect(
                AdmittedPolicyTests.refusal(item.policy(limit + 1))
                    == .tooManyInPolicy(section, count: limit + 1, limit: limit),
                "\(section)"
            )
        }
    }

    /// As many addresses as their share of the records would take more than the policy's share of the bytes.
    @Test func `addresses are refused for the bytes before they reach their share of the records`() {
        let address = ScopeEntry.Target.address(Fixture.documentationAddress)
        // The rest of the policy: its agent's key and record, and its one scope.
        let rest = ("example-agent".utf8.count + 2) + 12 + 76
        let most = (TableBudget.policyBytes - rest) / 28
        #expect(AdmittedPolicyTests.refusal(Self.entries(most, address)) == nil)
        #expect(AdmittedPolicyTests.refusal(Self.entries(most + 1, address))
            == .policyTooLargeForTable(bytes: rest + (most + 1) * 28))
        let limit = TableBudget.mostInPolicy(.addressEntries)
        #expect(AdmittedPolicyTests.refusal(Self.entries(limit + 1, address))
            == .tooManyInPolicy(.addressEntries, count: limit + 1, limit: limit))
    }

    @Test(arguments: PolicyCap.allCases)
    func `a policy is admitted at its share of the bytes and refused one entry past it, with what it would take`(
        _ cap: PolicyCap
    ) {
        var policy = cap.policy()
        #expect(AdmittedPolicyTests.refusal(policy) == nil)
        // An entry already in the list adds nothing; one that names nothing, on a port of its own, adds 12 bytes.
        let last = policy.scopes.count - 1
        policy.scopes[last].never += policy.scopes[last].never
        #expect(AdmittedPolicyTests.refusal(policy) == nil)
        policy.scopes[last].never.append(ScopeEntry(.anywhere, ports: PortRange(65535), direction: .inbound))
        let refusal: CompileRefusal = cap == .groups
            ? .tooManyInPolicy(.groupEntries, count: 130_305, limit: 130_304)
            : .policyTooLargeForTable(bytes: TableBudget.policyBytes + 12)
        #expect(AdmittedPolicyTests.refusal(policy) == refusal)
        // The pauses are not in the policy's share: beside a full policy, as many as there may be are admitted.
        let paused = PolicyLimit.pauses(costing: TablePoolBudget.pausesBytes, most: true)
        #expect(paused.count == TableBudget.pausedActors)
        #expect(AdmittedPolicyTests.refusal(cap.policy(paused: paused)) == nil)
    }
}
