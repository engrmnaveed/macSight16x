// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Each signal of policy-engine §4 alone: when it counts, when it does not, and that a fact that is not known
/// contributes nothing. Newness has its own tests (`NewnessTests`).
@Suite("Flow signals")
struct FlowSignalsTests {
    typealias Case = SignalCase

    static func claimed(_ text: String) -> ObservedHostName {
        Fixture.name(text, .tlsClientHello)
    }

    // MARK: The actor

    @Test func `only a session is an agent or a bot, and it says which`() {
        let destination = Fixture.named("docs.example")
        #expect(Case.signals(destination, from: Case.session(kind: .agent)).autonomy == .agent)
        #expect(Case.signals(destination, from: Case.session(kind: .bot)).autonomy == .bot)
        let others: [FlowActor] = [
            Case.app, .app(signature: nil), .possibleAgent(signature: TableFixture.app), .possibleAgent(signature: nil),
            .system(strength: .observed), .system(strength: .incomplete), .program, .notKnown,
        ]
        for actor in others {
            let signals = Case.signals(destination, from: actor)
            #expect(signals.autonomy == nil && !signals.has(.autonomousActor), "\(actor)")
        }
    }

    // MARK: Categories

    @Test func `a service that moves data out counts by a bound name, a claimed name or its address`() {
        #expect(Case.signals(Fixture.named("paste.example")).movesDataOut)
        #expect(Case.signals(Fixture.named("eu.paste.example")).movesDataOut)
        #expect(Case.signals(Fixture.destination([Self.claimed("paste.example")])).movesDataOut)
        // One such name among others is enough.
        #expect(Case.signals(Fixture.destination([Fixture.name("docs.example"), Self.claimed("paste.example")]))
            .movesDataOut)
        #expect(!Case.signals(Fixture.named("docs.example")).movesDataOut)
        #expect(!Case.signals(Fixture.named("notpaste.example")).movesDataOut)
        #expect(!Case.signals(Fixture.destination(address: nil)).movesDataOut)
        // It only raises the score, so it counts while the suffix list is not known too.
        #expect(Case.signals(Fixture.named("paste.example"), in: Case.table(suffixesKnown: false)).movesDataOut)
    }

    @Test func `a block or a shared domain that moves data out counts, by the IPv4 address in NAT64 as well`() throws {
        let classes = try DestinationClasses(identity: TableFixture.identity, services: [
            TableFixture.service(
                "example-tunnel", "tunnel",
                domains: [], shared: ["tunnel.example"], blocks: ["203.0.113.0/28"], scoring: .movesDataOut
            ),
        ])
        let table = try PolicyCompiler(
            registry: TableFixture.registry,
            classes: classes,
            suffixes: TableFixture.suffixes
        ).compile(CompileCase.policy())
        #expect(Case.signals(Fixture.at(Address.v4("203.0.113.7")), in: table).movesDataOut)
        #expect(Case.signals(Fixture.at(Address.v6("::ffff:203.0.113.7")), in: table).movesDataOut)
        #expect(Case.signals(Fixture.at(Address.v6("64:ff9b::203.0.113.7")), in: table).movesDataOut)
        #expect(!Case.signals(Fixture.at(Address.v4("203.0.113.77")), in: table).movesDataOut)
        #expect(Case.signals(Fixture.named("someone.tunnel.example"), in: table).movesDataOut)
        // The address counts beside a bound name.
        let both = Fixture.destination([Fixture.name("else.example")], address: Address.v4("203.0.113.7"))
        #expect(Case.signals(both, in: table).movesDataOut)
        // NAT64 raises the score and never lowers it: the address itself is in no service.
        #expect(Case.signals(Fixture.at(Address.v6("64:ff9b::203.0.113.7")), in: table).unrecognized == .noService)
    }

    @Test func `a lowering category counts by a bound name of the service's own, or by its address`() {
        #expect(Case.signals(Fixture.named("api.model.example")).lowering == .modelProvider)
        #expect(Case.signals(Fixture.named("code.example")).lowering == .codeHosting)
        #expect(Case.signals(Fixture.named("registry.example")).lowering == .packageRegistry)
        #expect(Case.signals(Fixture.at(Case.atCodeHost)).lowering == .codeHosting)
        #expect(Case.signals(Fixture.at(Address.v6("2001:db8:aa::1"))).lowering == .modelProvider)
        // Documentation lowers nothing, and neither does the analytics service inside the code host's domain.
        #expect(Case.signals(Fixture.named("docs.example")).lowering == nil)
        #expect(Case.signals(Fixture.named("api.code.example")).lowering == nil)
    }

    @Test func `a claimed name, a shared domain or a second name never lowers the score`() {
        #expect(Case.signals(Fixture.destination([Self.claimed("code.example")])).lowering == nil)
        #expect(Case.signals(Fixture.destination([Fixture.name("code.example", .dnsAnswer)])).lowering == nil)
        #expect(Case.signals(Fixture.named("someone.pages.example")).lowering == nil)
        #expect(Case.signals(Fixture.destination([Fixture.name("code.example"), Self.claimed("registry.example")]))
            .lowering == nil)
        // A flow given two names of its own goes by neither, though a service that lowers the score has each.
        #expect(Case.signals(Fixture.destination([Fixture.name("code.example"), Fixture.name("registry.example")]))
            .lowering == nil)
        // A bound name is what is read, so the address does not lower it.
        let named = Fixture.destination([Fixture.name("else.example")], address: Case.atCodeHost)
        #expect(Case.signals(named).lowering == nil)
    }

    @Test func `while the suffix list is not known no class lowers, recognizes or excuses a port`() {
        let table = Case.table(suffixesKnown: false)
        for destination in [Fixture.named("code.example"), Fixture.at(Case.atCodeHost)] {
            #expect(Case.signals(destination, in: table).lowering == nil)
            // Every screen still names the code host for it, so it is not said to be one Sight doesn't recognize.
            #expect(Case.signals(destination, in: table).unrecognized == .ownerNotCertain)
        }
        #expect(Case.signals(Fixture.named("else.example"), in: table).unrecognized == .noService)
        #expect(Case.signals(Fixture.at(Case.elsewhere), in: table).unrecognized == .noService)
        let ssh = Fixture.destination([Fixture.name("code.example")], port: 22)
        #expect(Case.signals(ssh, in: table).unusualPort == 22)
        #expect(Case.signals(ssh).unusualPort == nil)
    }

    // MARK: The name and the service

    @Test func `an address with no bound name is a bare address, and a claimed name only changes what is said`() {
        #expect(Case.signals(Fixture.at(Case.elsewhere)).bareAddress == .noName)
        #expect(Case.signals(Fixture.destination([Self.claimed("code.example")])).bareAddress == .onlyClaimedNames)
        #expect(Case.signals(Fixture.destination([Fixture.name("code.example", .dnsAnswer)])).bareAddress
            == .onlyClaimedNames)
        #expect(Case.signals(Fixture.named("else.example")).bareAddress == nil)
        #expect(Case.signals(Fixture.destination([Fixture.name("x.example", .dnsAnswer), Fixture.name("y.example")]))
            .bareAddress == nil)
        // A bound name that the server name contradicts is no longer one to go by.
        #expect(Case.signals(Fixture.destination([Self.claimed("x.example"), Fixture.name("y.example")])).bareAddress
            == .onlyClaimedNames)
        // Text that is no name is no name, claimed or not.
        #expect(Case.signals(Fixture.destination([Self.claimed("not a name")])).bareAddress == .noName)
        // With no address there is nothing to call bare.
        #expect(Case.signals(Fixture.destination(address: nil)).bareAddress == nil)
        #expect(Case.signals(Fixture.destination([Self.claimed("code.example")], address: nil)).bareAddress == nil)
    }

    @Test func `a destination is not recognized unless every bound name, or its address, is a service's own`() {
        func unrecognized(_ destination: FlowDestination) -> Unrecognized? {
            Case.signals(destination).unrecognized
        }
        #expect(unrecognized(Fixture.named("docs.example")) == nil)
        #expect(unrecognized(Fixture.at(Case.atCodeHost)) == nil)
        #expect(unrecognized(Fixture.named("else.example")) == .noService)
        #expect(unrecognized(Fixture.at(Case.elsewhere)) == .noService)
        #expect(unrecognized(Fixture.destination([Self.claimed("docs.example")])) == .noService)
        // The knowledge base names a service for these, which does not say whose they are: a customer's page on a
        // domain many share, and one name of two.
        #expect(unrecognized(Fixture.named("someone.pages.example")) == .ownerNotCertain)
        let two = [Fixture.name("docs.example"), Fixture.name("else.example")]
        #expect(unrecognized(Fixture.destination(two)) == .ownerNotCertain)
        // Nothing can be said of a destination that is not known.
        #expect(unrecognized(Fixture.destination(address: nil)) == nil)
        #expect(unrecognized(Fixture.destination([Self.claimed("else.example")], address: nil)) == nil)
    }

    // MARK: Uploads

    static func upload(
        _ bytes: Observed<UInt64>,
        to destination: FlowDestination = Fixture.named("else.example"),
        usual: UInt64? = nil,
        shed: Bool = false,
        from actor: FlowActor = SignalCase.session()
    ) -> LargeUpload? {
        let table = Case.table(
            agent: [Case.name("reached.example")],
            usual: usual.map { [Fixture.agentActor: $0] } ?? [:]
        )
        var facts = Case.quiet
        facts.sentBytes = bytes
        return Case.signals(
            destination,
            from: actor,
            facts: facts,
            in: table.with(header: table.header.with(usualUploadsShed: shed))
        ).upload
    }

    @Test func `over 10 MB counts for any destination, and exactly 10 MB does not`() {
        for destination in [Fixture.named("else.example"), Fixture.named("reached.example")] {
            #expect(Self.upload(.known(10_000_000), to: destination) == nil)
            #expect(Self.upload(.known(10_000_001), to: destination)
                == LargeUpload(bytes: 10_000_001, isOverKnownUsual: false, isOverSizeLimit: true))
        }
        #expect(Self.upload(.known(10_000_001), from: .notKnown)?.isOverSizeLimit == true)
        #expect(Self.upload(.known(10_000_001), to: Fixture.destination(address: nil))?.isOverSizeLimit == true)
        #expect(Self.upload(.unknown(.notReported)) == nil)
    }

    @Test func `over five times the usual counts only for a destination new for the actor`() {
        #expect(Self.upload(.known(5000), usual: 1000) == nil)
        #expect(Self.upload(.known(5001), usual: 1000)
            == LargeUpload(bytes: 5001, isOverKnownUsual: true, isOverSizeLimit: false))
        #expect(Self.upload(.known(5001), to: Fixture.named("reached.example"), usual: 1000) == nil)
        #expect(Self.upload(.known(20_000_000), usual: 1000)
            == LargeUpload(bytes: 20_000_000, isOverKnownUsual: true, isOverSizeLimit: true))
        // An actor that usually sends nothing, and one whose usual is past any upload.
        #expect(Self.upload(.known(1), usual: 0)?.isOverKnownUsual == true)
        #expect(Self.upload(.known(0), usual: 0) == nil)
        #expect(Self.upload(.known(.max), usual: .max)
            == LargeUpload(bytes: .max, isOverKnownUsual: false, isOverSizeLimit: true))
        #expect(Self.upload(.known(5001), usual: .max / 5 + 1) == nil)
        // Where nobody can say whether the destination is new, only the size limit counts.
        let nowhere = Fixture.destination(address: nil)
        #expect(Self.upload(.known(5001), to: nowhere, usual: 1000) == nil)
        #expect(Self.upload(.known(1), to: nowhere, shed: true) == nil)
        #expect(Self.upload(.known(20_000_000), to: nowhere, usual: 1000)?.isOverKnownUsual == false)
    }

    @Test func `with no usual known only the size limit counts, unless usual uploads were left out of the table`() {
        #expect(Self.upload(.known(9_999_999)) == nil)
        // Left out: the actor is taken to send nothing usually, and the comparison is never said to be known.
        #expect(Self.upload(.known(1), shed: true)
            == LargeUpload(bytes: 1, isOverKnownUsual: false, isOverSizeLimit: false))
        #expect(Self.upload(.known(0), shed: true) == nil)
        #expect(Self.upload(.known(1), to: Fixture.named("reached.example"), shed: true) == nil)
        // The bytes are kept as measured even where they do not count.
        let quiet = Case.signals(Fixture.named("reached.example"), facts: Case.nothingKnown)
        #expect(quiet.sentBytes == .unknown(.notReported) && quiet.upload == nil)
        // One the table still holds is compared as usual.
        #expect(Self.upload(.known(5000), usual: 1000, shed: true) == nil)
        #expect(Self.upload(.known(5001), usual: 1000, shed: true)?.isOverKnownUsual == true)
    }

    // MARK: The port

    @Test func `a port other than 80, 443 and the service's own is unusual`() {
        func port(_ port: UInt16, _ names: [ObservedHostName], _ address: InternetAddress = Case.elsewhere) -> UInt16? {
            Case.signals(Fixture.destination(names, address: address, port: port)).unusualPort
        }
        #expect(port(80, []) == nil && port(443, []) == nil && port(0, []) == nil)
        #expect(port(8443, []) == 8443 && port(22, []) == 22 && port(79, []) == 79 && port(444, []) == 444)
        // The code host takes port 22 at its own names and in its block.
        #expect(port(22, [Fixture.name("code.example")]) == nil)
        #expect(port(22, [], Case.atCodeHost) == nil)
        #expect(port(23, [Fixture.name("code.example")]) == 23)
        // Not at a claimed name, a customer's page, another service's name, or beside an unrecognized name.
        #expect(port(22, [Self.claimed("code.example")]) == 22)
        #expect(port(22, [Fixture.name("someone.pages.example")]) == 22)
        #expect(port(22, [Fixture.name("docs.example")]) == 22)
        #expect(port(22, [Fixture.name("code.example"), Fixture.name("else.example")]) == 22)
        #expect(Case.signals(Fixture.destination(address: nil)).unusualPort == nil)
    }

    @Test func `the remote port of an inbound flow says nothing`() {
        func port(_ direction: Observed<Direction>) -> UInt16? {
            Case.signals(Fixture.destination(address: Case.elsewhere, port: 51000, direction: direction)).unusualPort
        }
        #expect(port(.known(.outbound)) == 51000)
        #expect(port(.known(.inbound)) == nil)
        #expect(port(.unknown(.notReported)) == 51000)
    }

    // MARK: The local network, and being away

    @Test func `ten devices on the local network within a minute are many`() {
        func devices(_ count: Observed<Int>) -> Int? {
            var facts = Case.quiet
            facts.localDevicesInLastMinute = count
            return Case.signals(Fixture.named("docs.example"), facts: facts).localDevices
        }
        #expect(devices(.known(9)) == nil && devices(.known(0)) == nil && devices(.known(-1)) == nil)
        #expect(devices(.known(10)) == 10 && devices(.known(250)) == 250)
        #expect(devices(.unknown(.notReported)) == nil)
    }

    @Test func `nobody is at the Mac with the screen locked or idle over ten minutes`() {
        func away(_ locked: Observed<Bool>, _ idle: Observed<Duration>) -> Bool {
            var facts = Case.quiet
            facts.screenIsLocked = locked
            facts.idleTime = idle
            return Case.signals(Fixture.named("docs.example"), facts: facts).isAway
        }
        #expect(!away(.known(false), .known(.seconds(600))))
        #expect(away(.known(false), .known(.seconds(600) + .nanoseconds(1))))
        #expect(away(.known(true), .known(.zero)))
        // One fact alone is enough, and one that is not known says nothing.
        #expect(away(.known(true), .unknown(.notReported)))
        #expect(away(.unknown(.notReported), .known(.seconds(601))))
        #expect(!away(.unknown(.notReported), .known(.seconds(600))))
        #expect(!away(.known(false), .unknown(.notReported)))
        #expect(!away(.unknown(.notReported), .unknown(.notReported)))
    }

    // MARK: This Mac

    @Test func `this Mac itself is never new, bare, unrecognized or at an unusual port`() {
        let local: Set<SignalKind> = [.newForActor, .newForMac, .bareAddress, .notRecognized, .unusualPort]
        for address in ["127.0.0.1", "127.8.9.10", "::1", "::ffff:127.0.0.1", "0.0.0.0", "::"] {
            let destination = Fixture.destination(address: Address.any(address), port: 3000)
            #expect(Case.signals(destination).kinds == [.autonomousActor], "\(address)")
        }
        // The unspecified addresses are this Mac only as the far end of an outbound flow.
        for direction in [Observed.known(Direction.inbound), .unknown(.notReported)] {
            let loopback = Fixture.destination(address: Address.v4("127.0.0.1"), port: 3000, direction: direction)
            #expect(local.isDisjoint(with: Case.signals(loopback).kinds), "\(direction)")
            let unspecified = Fixture.destination(address: Address.v4("0.0.0.0"), port: 3000, direction: direction)
            #expect(Case.signals(unspecified).bareAddress == .noName, "\(direction)")
        }
        // A name does not make a destination this Mac, and an address on the local network is not this Mac.
        #expect(Case.signals(Fixture.named("localhost")).newForActor == .new)
        #expect(Case.signals(Fixture.at(Address.v4("10.0.0.2"))).bareAddress == .noName)
    }

    @Test func `the other signals count for this Mac as everywhere`() {
        var facts = Case.quiet
        facts.sentBytes = .known(10_000_001)
        facts.screenIsLocked = .known(true)
        let signals = Case.signals(Fixture.at(Address.v4("127.0.0.1")), facts: facts)
        #expect(signals.kinds == [.autonomousActor, .largeUpload, .away])
    }

    @Test func `a name never lowers the score of a flow to this Mac`() {
        // Without this, the name of a code host on a loopback address, which a hosts file or a proxy can give, took
        // two points off an upload to a local tunnel.
        var facts = Case.quiet
        facts.sentBytes = .known(10_000_001)
        facts.screenIsLocked = .known(true)
        for names in [[], [Fixture.name("code.example")], [Fixture.name("api.model.example")]] {
            let destination = Fixture.destination(names, address: Address.v4("127.0.0.1"), port: 9050)
            let signals = Case.signals(destination, facts: facts)
            #expect(signals.lowering == nil && signals.score == 6, "\(names.count)")
        }
    }
}
