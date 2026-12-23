// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What the prompt says of all the flows it asks about, and where each of its choices reaches (policy-engine §6).
@Suite("Hold prompt")
struct HoldPromptTests {
    // MARK: All its flows

    @Test func `it gives the ports of every flow that waits, and not of one that closed`() {
        var bench = HoldBench()
        bench.hold(bench.flow(to: Places.host("drop.example", port: 443)))
        let ssh = bench.flow(to: Places.host("drop.example", port: 22))
        bench.hold(ssh)
        bench.hold(bench.flow(to: Places.host("drop.example", port: 443)))
        #expect(bench.queue.prompt?.flowsWaiting == 3)
        #expect(bench.queue.prompt?.ports == [22, 443])
        #expect(bench.queue.prompt?.hasPortNotKnown == false)
        bench.hold(bench.flow(to: Fixture.destination([Fixture.name("drop.example")], address: nil)))
        #expect(bench.queue.prompt?.ports == [22, 443])
        #expect(bench.queue.prompt?.hasPortNotKnown == true)
        _ = bench.queue.flowClosed(ssh.flow, at: bench.clock.now)
        #expect(bench.queue.prompt?.ports == [443])
    }

    @Test func `the ports are at most one for each flow that waits`() {
        var bench = HoldBench()
        for port in 1 ... 40 {
            bench.hold(bench.flow(to: Places.host("drop.example", port: UInt16(port))))
        }
        #expect(bench.queue.prompt?.flowsWaiting == 32)
        #expect(bench.queue.prompt?.ports == Array(1 ... 32))
    }

    @Test func `the port of an inbound flow's caller is not given as one it reaches`() {
        var bench = HoldBench()
        bench.hold(bench.flow(to: Places.onThisMac(50001, .known(.inbound))))
        #expect(bench.queue.prompt?.ports == [])
        #expect(bench.queue.prompt?.hasPortNotKnown == true)
    }

    /// Amounts of flows on one hold, and what the prompt says of them all.
    static let amounts: [(flows: [HoldAmount], prompt: HoldAmounts)] = [
        ([.atStart], HoldAmounts(attempted: nil, hasNotKnown: true, alreadySent: 0)),
        (
            [.atStart, .midFlow(alreadySent: 9_000_000, attempted: .known(487_654_321))],
            HoldAmounts(attempted: 487_654_321, hasNotKnown: true, alreadySent: 9_000_000)
        ),
        (
            [
                .midFlow(alreadySent: 5, attempted: .known(70)), .midFlow(alreadySent: 60, attempted: .known(61)),
                .midFlow(alreadySent: 0, attempted: .known(8)),
            ],
            HoldAmounts(attempted: 139, hasNotKnown: false, alreadySent: 65)
        ),
        (
            [
                .midFlow(alreadySent: 0, attempted: .known(0)),
                .midFlow(alreadySent: 0, attempted: .unknown(.notReported)),
            ],
            HoldAmounts(attempted: 0, hasNotKnown: true, alreadySent: 0)
        ),
        // An upload split over as many flows as wait on one hold.
        (
            Array(
                repeating: .midFlow(alreadySent: 1000, attempted: .known(1_200_000)), count: WaitingHold.mostFlows
            ),
            HoldAmounts(attempted: 38_400_000, hasNotKnown: false, alreadySent: 32000)
        ),
        // More than there can be stays the most there can be.
        (
            Array(repeating: .midFlow(alreadySent: .max, attempted: .known(.max)), count: 2),
            HoldAmounts(attempted: .max, hasNotKnown: false, alreadySent: .max)
        ),
    ]

    @Test(arguments: amounts.indices)
    func `it adds up the amounts of the flows that wait, and says whether any is not known`(_ index: Int) {
        for flows in [Self.amounts[index].flows, Self.amounts[index].flows.reversed()] {
            var bench = HoldBench()
            for amount in flows {
                bench.hold(bench.flow(amount: amount))
            }
            #expect(bench.queue.prompt?.amounts == Self.amounts[index].prompt)
        }
    }

    /// What a program sent before it gave up has left this Mac all the same.
    @Test func `the amounts are not those of a flow that closed, but its data still left`() {
        var bench = HoldBench()
        bench.hold(bench.flow(amount: .midFlow(alreadySent: 0, attempted: .known(3))))
        let upload = bench.flow(amount: .midFlow(alreadySent: 9, attempted: .known(400)))
        bench.hold(upload)
        #expect(bench.queue.prompt?.amounts == HoldAmounts(attempted: 403, hasNotKnown: false, alreadySent: 9))
        #expect(bench.queue.prompt?.flowsJoined == 2)
        _ = bench.queue.flowClosed(upload.flow, at: bench.clock.now)
        #expect(bench.queue.prompt?.amounts == HoldAmounts(attempted: 3, hasNotKnown: false, alreadySent: 9))
        #expect(bench.queue.prompt?.amounts.isBeforeAnyData == false)
        // That one is missing can be told.
        #expect(bench.queue.prompt?.flowsWaiting == 1)
        #expect(bench.queue.prompt?.flowsJoined == 2)
    }

    // MARK: Who a pause covers

    /// Who holds a flow, and who a pause given on its prompt covers.
    static let owners: [(actor: FlowActor, owner: ActorRef?)] = [
        (Holder.session(), try! .agent(key: Fixture.agent)),
        (Holder.signedApp, .app(signature: Holder.app)),
        (.possibleAgent(signature: Holder.app), .app(signature: Holder.app)),
        (.app(signature: nil), nil),
        (.system(strength: .observed), .system),
        (.system(strength: .remembered), nil),
        (.program, nil),
        (.notKnown, nil),
    ]

    /// The prompt gives nobody it could not pause: `pause` with what it gives ends its hold.
    @Test(arguments: owners.indices)
    func `it says who a pause covers, and a pause of them ends the hold`(_ index: Int) {
        let (actor, owner) = Self.owners[index]
        var bench = HoldBench()
        bench.hold(bench.flow(actor, reason: .rule))
        #expect(bench.queue.prompt?.owner == owner)
        guard let owner else { return }
        #expect(bench.queue.pause(owner, at: bench.clock.now).map(\.ending) == [.stoppedByPause])
    }

    // MARK: Where a choice reaches

    static let serviceKey = try! ServiceKey("example-files")
    static let service = KnowledgeService(
        "example-files", .codeHosting, domains: ["files.example"], shared: ["pages.example"]
    )

    /// A destination, where Add to scope reaches with the entry it adds, and where any other choice reaches.
    struct Reach: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let destination: FlowDestination
        let scope: AnswerTarget?
        let entry: ScopeEntry?
        let other: AnswerTarget
    }

    static func host(_ name: String) -> AnswerTarget {
        .host(Fixture.domain(name).host, address: nil)
    }

    static let database = AnswerTarget.thisMac(Address.v4("127.0.0.1"), port: 5432)
    static let address = AnswerTarget.address(Fixture.documentationAddress)

    static let reaches: [Reach] = [
        Reach(
            testDescription: "a host on a service's own domain",
            destination: Fixture.named("api.files.example"),
            scope: .service(serviceKey),
            entry: ScopeEntry(.service(serviceKey)),
            other: host("api.files.example")
        ),
        Reach(
            testDescription: "a host on a domain many customers share",
            destination: Fixture.named("user.pages.example"),
            scope: host("user.pages.example"),
            entry: ScopeEntry(.host(Fixture.domain("user.pages.example"))),
            other: host("user.pages.example")
        ),
        Reach(
            testDescription: "a host on no service that is known",
            destination: Fixture.named("drop.example"),
            scope: host("drop.example"),
            entry: ScopeEntry(.host(Fixture.domain("drop.example"))),
            other: host("drop.example")
        ),
        Reach(
            testDescription: "a claimed name on a service's domain",
            destination: Fixture.destination([Fixture.name("api.files.example", .tlsClientHello)]),
            scope: address,
            entry: ScopeEntry(.address(Fixture.documentationAddress)),
            other: address
        ),
        Reach(
            testDescription: "a port of this Mac",
            destination: Places.database,
            scope: database,
            entry: ScopeEntry(.address(Address.v4("127.0.0.1")), ports: PortRange(5432)),
            other: database
        ),
        Reach(
            testDescription: "a host the policy cannot name",
            destination: Places.unheld,
            scope: nil,
            entry: nil,
            other: .host(
                HostName(ObservedString("cdn_1.shared.example"))!, address: Fixture.documentationAddress
            )
        ),
        Reach(
            testDescription: "nothing known",
            destination: Places.nowhere,
            scope: nil,
            entry: nil,
            other: .notKnown
        ),
    ]

    @Test(arguments: reaches)
    func `it says where each choice reaches, and that is what the change names`(_ reach: Reach) throws {
        let compiler = try KnowledgeBaseFixture.compiler([Self.service])
        var bench = HoldBench()
        bench.hold(bench.flow(to: reach.destination))
        let prompt = try #require(bench.queue.prompt)
        for choice in HoldChoice.allCases where choice != .addToScope {
            let expected = prompt.choices.contains(choice) ? reach.other : nil
            #expect(prompt.reach(of: choice, with: compiler) == expected)
        }
        #expect(prompt.reach(of: .addToScope, with: compiler) == reach.scope)
        // With no knowledge base every host stands for itself, and also while the suffix list is not known.
        let listNotKnown = try KnowledgeBaseFixture.compiler([Self.service], suffixes: .notRead)
        for other in [HoldBench.noServices, listNotKnown] {
            #expect(prompt.reach(of: .addToScope, with: other) == (reach.scope == nil ? nil : reach.other))
        }
        if let entry = reach.entry {
            #expect(try bench.addition(with: compiler).entry == entry)
        } else {
            #expect(bench.change(.addToScope, with: compiler) == nil)
        }
    }

    /// An entry for the service would let through its domains' own names alone then, and the person would be asked
    /// about this host again.
    @Test func `with the suffix list not known an entry still lets the host through`() throws {
        let compiler = try KnowledgeBaseFixture.compiler([Self.service], suffixes: .notRead)
        var bench = HoldBench()
        bench.hold(bench.flow(to: Fixture.named("api.files.example")))
        let addition = try bench.addition(with: compiler)
        #expect(addition.entry == ScopeEntry(.host(Fixture.domain("api.files.example"))))
        var policy = CompileCase.policy(scopes: [CompileCase.scope(1)])
        try policy.store(policy.applying(.addition(addition)), compiler: compiler)
        let session = try FlowSession(root: Holder.root(), kind: .agent, chain: .none, project: .known(Fixture.project))
        let table = try TableReference(compiler.compile(policy, generation: 1, sessions: [session]))
        let flow = TableReference.Flow(
            actor: Fixture.agentActor, session: session.root, destination: Fixture.named("api.files.example")
        )
        #expect(table.verdict(flow) == .pass)
    }

    /// The person is asked about each host that waits; the entry they gave is for the flows to come.
    @Test func `an entry for a whole service leaves the holds for its other hosts waiting`() throws {
        let compiler = try KnowledgeBaseFixture.compiler([Self.service])
        var bench = HoldBench()
        let named = try bench.wait(bench.flow(to: Fixture.named("api.files.example")))
        let other = try bench.wait(bench.flow(to: Fixture.named("cdn.files.example")))
        #expect(try bench.addition(with: compiler).entry == ScopeEntry(.service(Self.serviceKey)))
        #expect(bench.answer(named, .addToScope).ends.map(\.hold) == [named])
        #expect(bench.queue.prompt?.hold == other)
    }
}
