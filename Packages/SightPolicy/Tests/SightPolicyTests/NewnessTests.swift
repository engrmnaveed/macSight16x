// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// "New for this actor" and "new for this Mac" (policy-engine §4, §8.2, §8.7): whose history is read, what a record
/// covers, and that only a bound name or the address is ever read.
@Suite("Newness")
struct NewnessTests {
    typealias Case = SignalCase

    static func newForActor(_ text: String, _ reached: Set<KnownDestination>, suffixesKnown: Bool = true) -> Newness {
        Case.signals(Fixture.named(text), in: Case.table(agent: reached, suffixesKnown: suffixesKnown)).newForActor
    }

    // MARK: Whose history

    @Test func `an actor's own history is read for it, and this Mac's for the Mac`() {
        let table = Case.table(
            agent: [Case.name("agent.example")],
            app: [Case.name("app.example")],
            mac: [Case.name("mac.example")]
        )
        func newness(_ text: String, _ actor: FlowActor) -> [Newness] {
            let signals = Case.signals(Fixture.named(text), from: actor, in: table)
            return [signals.newForActor, signals.newForMac]
        }
        #expect(newness("agent.example", Case.session()) == [.notNew, .notNew])
        #expect(newness("app.example", Case.session()) == [.new, .new])
        #expect(newness("mac.example", Case.session()) == [.new, .notNew])
        #expect(newness("app.example", Case.app) == [.notNew, .notNew])
        #expect(newness("agent.example", Case.app) == [.new, .new])
        #expect(newness("mac.example", Case.app) == [.new, .notNew])
        // A program that may be an agent is read as the app it is.
        #expect(newness("app.example", .possibleAgent(signature: TableFixture.app)) == [.notNew, .notNew])
    }

    @Test func `an agent or macOS that the table does not name has reached nothing`() {
        let table = Case.table(mac: [Case.name("mac.example")])
        let other = Case.session(TableFixture.root(pid: 9, agent: Fixture.otherAgent))
        for actor in [other, .system(strength: .observed), .system(strength: .incomplete)] {
            let signals = Case.signals(Fixture.named("mac.example"), from: actor, in: table)
            #expect(signals.newForActor == .new && signals.newForMac == .notNew, "\(actor)")
        }
    }

    @Test func `for an actor whose history is not kept newness cannot be told, and contributes nothing`() throws {
        let table = Case.table(mac: [Case.name("mac.example")])
        let unscoped = try AppSignature(team: "EXAMPLETM7", signingIdentifier: "com.example.viewer")
        let actors: [FlowActor] = [
            .app(signature: unscoped), .possibleAgent(signature: unscoped), .app(signature: nil),
            .possibleAgent(signature: nil), .program, .notKnown,
        ]
        for actor in actors {
            let signals = Case.signals(Fixture.named("else.example"), from: actor, in: table)
            #expect(signals.newForActor == .notKnown && !signals.has(.newForActor), "\(actor)")
            #expect(signals.newForMac == .new, "\(actor)")
        }
    }

    @Test func `an app the table names only in a rule has no history kept`() throws {
        let viewer = try AppSignature(team: "EXAMPLETM7", signingIdentifier: "com.example.viewer")
        let rule = Rule(
            id: TableFixture.ruleID(1),
            subject: .actor(.app(signature: viewer)),
            destination: ScopeEntry(.anywhere),
            verdict: .note
        )
        let table = try TableFixture.compiler.compile(CompileCase.policy(rules: [rule]))
        #expect(TableReader(table).place(of: .app(signature: viewer)) != nil)
        let signals = Case.signals(Fixture.named("else.example"), from: .app(signature: viewer), in: table)
        #expect(signals.newForActor == .notKnown)
    }

    @Test func `what the actor reached is not new for the Mac, even with the Mac's record left out`() {
        let table = Case.table(agent: [.address(Case.elsewhere)])
        #expect(!table.knownAddresses.contains { $0.actor == TableLimits.wholeMac })
        let signals = Case.signals(Fixture.at(Case.elsewhere), in: table)
        #expect(signals.newForActor == .notNew && signals.newForMac == .notNew)
    }

    @Test func `history left out to fit is said, so that no sentence calls a destination new`() {
        let table = Case.table()
        #expect(Case.signals(Fixture.named("else.example"), in: table).historyIsWhole)
        let shed = Case.signals(
            Fixture.named("else.example"),
            in: table.with(header: table.header.with(knownShed: true))
        )
        #expect(!shed.historyIsWhole && shed.newForActor == .new)
    }

    @Test func `history that is there and cannot be read is never called whole, so nothing it holds is called new`() {
        // With the suffix list not known the record of the service is there, for the agent and for the Mac, and is not
        // read: the code host looks new, the stricter side, and no sentence may say that it is.
        let reached: Set = [Case.service("example-code-host")]
        let known = Case.signals(Fixture.named("code.example"), in: Case.table(agent: reached, mac: reached))
        #expect(known.newForActor == .notNew && known.newForMac == .notNew && known.historyIsWhole)
        let table = Case.table(agent: reached, mac: reached, suffixesKnown: false)
        #expect(table.knownNames.contains { $0.kind == .service })
        let unread = Case.signals(Fixture.named("code.example"), in: table)
        #expect(unread.newForActor == .new && unread.newForMac == .new && !unread.historyIsWhole)
    }

    // MARK: What a record covers

    @Test func `a registrable domain covers every name under it, and an exact host only itself`() {
        let reached: Set = [Case.name("www.cdn.example"), Case.name("sts.amazonaws.com")]
        #expect(Self.newForActor("cdn.example", reached) == .notNew)
        #expect(Self.newForActor("a.b.cdn.example", reached) == .notNew)
        #expect(Self.newForActor("notcdn.example", reached) == .new)
        #expect(Self.newForActor("sts.amazonaws.com", reached) == .notNew)
        #expect(Self.newForActor("a.sts.amazonaws.com", reached) == .new)
        #expect(Self.newForActor("amazonaws.com", reached) == .new)
        #expect(Self.newForActor("x.s3.amazonaws.com", reached) == .new)
    }

    @Test func `a service reached covers every name and address of its own`() {
        let reached: Set = [Case.service("example-code-host")]
        #expect(Self.newForActor("code.example", reached) == .notNew)
        #expect(Self.newForActor("git.code.example", reached) == .notNew)
        #expect(Case.signals(Fixture.at(Case.atCodeHost), in: Case.table(agent: reached)).newForActor == .notNew)
        #expect(Case.signals(Fixture.at(Case.elsewhere), in: Case.table(agent: reached)).newForActor == .new)
        // The analytics service inside its domain is another, and so is a customer's page on its shared domain.
        #expect(Self.newForActor("api.code.example", reached) == .new)
        #expect(Self.newForActor("someone.pages.example", reached) == .new)
    }

    @Test func `a name of a service is read only by the service, or as the exact host`() throws {
        // Reached before the knowledge base listed the service, the registrable domain is a wider record than its name:
        // another service may be under it. The exact host is always itself.
        let reached: Set = [Case.name("code.example")]
        #expect(try #require(Case.table(agent: reached).knownNames.first).kind == .registrableDomain)
        #expect(Self.newForActor("code.example", reached) == .new)
        #expect(Self.newForActor("api.code.example", reached) == .new)
        #expect(Self.newForActor("code.example", reached, suffixesKnown: false) == .notNew)
    }

    @Test func `newness never goes through a domain many customers share`() {
        #expect(Self.newForActor("other.pages.example", [Case.name("someone.pages.example")]) == .new)
        // A customer's own domain under a hosting suffix is its own.
        #expect(Self.newForActor("a.someone.github.io", [Case.name("someone.github.io")]) == .notNew)
        #expect(Self.newForActor("other.github.io", [Case.name("someone.github.io")]) == .new)
    }

    @Test func `while the suffix list is not known only exact hosts and addresses count as reached`() {
        let reached: Set = [
            Case.name("www.cdn.example"), Case.service("example-code-host"), .address(Case.elsewhere),
        ]
        #expect(Self.newForActor("www.cdn.example", reached, suffixesKnown: false) == .notNew)
        #expect(Self.newForActor("cdn.example", reached, suffixesKnown: false) == .new)
        #expect(Self.newForActor("a.www.cdn.example", reached, suffixesKnown: false) == .new)
        #expect(Self.newForActor("code.example", reached, suffixesKnown: false) == .new)
        let table = Case.table(agent: reached, suffixesKnown: false)
        #expect(Case.signals(Fixture.at(Case.elsewhere), in: table).newForActor == .notNew)
        #expect(Case.signals(Fixture.at(Case.atCodeHost), in: table).newForActor == .new)
    }

    // MARK: What is read of the flow

    @Test func `with a bound name the address is not read, and with a second one the name kept and the address are`() {
        let table = Case.table(agent: [Case.name("a.example"), Case.name("b.example"), .address(Case.elsewhere)])
        func newness(_ names: [String], _ address: InternetAddress) -> Newness {
            Case.signals(Fixture.destination(names.map { Fixture.name($0) }, address: address), in: table).newForActor
        }
        let other = Address.v4("203.0.113.8")
        #expect(newness(["a.example"], other) == .notNew)
        #expect(newness(["c.example"], Case.elsewhere) == .new)
        #expect(newness([], Case.elsewhere) == .notNew)
        // Neither of two names ties the flow to its address, so the one kept vouches for nothing. It was reached, or
        // the flow is new, and so was the address.
        #expect(newness(["a.example", "b.example"], other) == .new)
        #expect(newness(["c.example", "a.example"], Case.elsewhere) == .new)
        #expect(newness(["a.example", "b.example"], Case.elsewhere) == .notNew)
    }

    @Test func `a claimed name is never read`() {
        let reached: Set = [Case.name("a.example"), .address(Case.elsewhere)]
        let table = Case.table(agent: reached, mac: reached)
        func newness(_ names: [ObservedHostName], _ address: InternetAddress?) -> [Newness] {
            let signals = Case.signals(Fixture.destination(names, address: address), in: table)
            return [signals.newForActor, signals.newForMac]
        }
        let other = Address.v4("203.0.113.8")
        for source in [NameSource.tlsClientHello, .dnsAnswer] {
            // It neither makes an address that is new look reached, nor one that was reached look new: the history
            // never takes a claimed name, so it would look new at every visit.
            #expect(newness([Fixture.name("a.example", source)], other) == [.new, .new], "\(source)")
            #expect(newness([Fixture.name("c.example", source)], Case.elsewhere) == [.notNew, .notNew], "\(source)")
            #expect(newness([Fixture.name("a.example", source)], nil) == [.notKnown, .notKnown], "\(source)")
        }
        // Beside a bound name a DNS answer changes nothing either. Another server name does: the bound name then
        // vouches for nothing, and the address, which nothing reached, is new.
        func both(_ source: NameSource) -> [ObservedHostName] {
            [Fixture.name("a.example"), Fixture.name("c.example", source)]
        }
        #expect(newness(both(.dnsAnswer), other) == [.notNew, .notNew])
        #expect(newness(both(.tlsClientHello), other) == [.new, .new])
    }

    @Test func `an address is read in its one form, and NAT64 is an address of its own`() {
        let table = Case.table(agent: [.address(Case.elsewhere)])
        #expect(Case.signals(Fixture.at(Address.v6("::ffff:203.0.113.7")), in: table).newForActor == .notNew)
        #expect(Case.signals(Fixture.at(Address.v6("64:ff9b::203.0.113.7")), in: table).newForActor == .new)
        #expect(Case.signals(Fixture.at(Address.v6("::203.0.113.7")), in: table).newForActor == .new)
    }

    @Test func `a name bound without an address is read by the name`() {
        let table = Case.table(agent: [Case.name("a.example")])
        let reached = Fixture.destination([Fixture.name("a.example")], address: nil)
        #expect(Case.signals(reached, in: table).newForActor == .notNew)
        let other = Fixture.destination([Fixture.name("b.example")], address: nil)
        #expect(Case.signals(other, in: table).newForActor == .new)
    }
}
