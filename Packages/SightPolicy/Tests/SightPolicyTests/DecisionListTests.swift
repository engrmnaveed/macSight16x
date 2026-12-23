// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// How a flow finds its entries in a list, long or short. An entry that is there and is not found lets through what the
/// person said never to, so each test names the fault it was written for.
@Suite("Decisions: entries found in a list")
struct DecisionListTests {
    typealias Case = DecisionCase
    typealias Answer = DecisionCase.Answer

    /// Entries on addresses no flow here goes to, before the one that counts: a short list, one that is just short
    /// enough to be gone through one by one, the shortest that is searched, and a long one.
    static let fillers = [0, PolicyEvaluator.fewEntries - 1, PolicyEvaluator.fewEntries, 40]

    static let siteV6 = Address.any("2001:db8::7")

    static func filler(_ count: Int) -> [ScopeEntry] {
        (0 ..< count).map { ScopeEntry(.address(.ipv4(192, 0, 2, UInt8($0)))) }
    }

    /// The block of `length` leading bits that holds an address.
    static func block(_ address: InternetAddress, _ length: UInt8) -> ScopeEntry.Target {
        let raw = PolicyAddress(address)
        return .range(try! AddressRange(
            prefix: PolicyAddress(
                family: raw.family,
                high: raw.high & AddressRange.highMask(raw.family, length),
                low: raw.low & AddressRange.lowMask(raw.family, length)
            ).internetAddress,
            length: length
        ))
    }

    /// Whether a scope's Never list stops a flow to an address.
    static func isStopped(by never: [ScopeEntry], _ address: InternetAddress, port: UInt16 = 443) -> Bool {
        var scope = Case.scope(onNew: .note)
        scope.never = never
        let site = Fixture.destination([], address: address, port: port)
        return Case.decide(site, under: Case.policy(scopes: [scope])).reason == .never
    }

    /// The faults: the search finds nothing at all, or leaves out one length of block.
    @Test(arguments: fillers) func `a Never on a block of any length stops, however long the list`(_ filler: Int) {
        let blocks: [(InternetAddress, [UInt8])] = [
            (SignalCase.elsewhere, [0, 7, 8, 15, 24, 31, 32]), (Self.siteV6, [0, 7, 32, 64, 65, 127, 128]),
        ]
        for (address, lengths) in blocks {
            for length in lengths {
                let never = Self.filler(filler) + [ScopeEntry(Self.block(address, length))]
                #expect(Self.isStopped(by: never, address), "\(address)/\(length) after \(filler)")
            }
        }
        #expect(!Self.isStopped(by: Self.filler(filler), SignalCase.elsewhere))
    }

    /// The fault: only the first entry of a block is read.
    @Test(arguments: fillers) func `a block listed twice stops at the ports of either entry`(_ filler: Int) {
        let block = Self.block(SignalCase.elsewhere, 24)
        let never = Self.filler(filler) + [22, 443].map { ScopeEntry(block, ports: PortRange($0)) }
        for (port, isStopped) in [(22, true), (443, true), (80, false)] as [(UInt16, Bool)] {
            #expect(Self.isStopped(by: never, SignalCase.elsewhere, port: port) == isStopped, "\(port) after \(filler)")
        }
    }

    /// The fault: only the first entry of a name is read, in a list of more entries than the flow has names.
    @Test func `a name listed twice stops at the ports of either entry`() {
        var scope = Case.scope()
        scope.never = (0 ..< 40).map { ScopeEntry(Case.host("other-\($0).example")) }
            + [22, 443].map { ScopeEntry(Case.host("some.example"), ports: PortRange($0)) }
        for (port, isStopped) in [(22, true), (443, true), (80, false)] as [(UInt16, Bool)] {
            let site = Fixture.destination([Fixture.name("some.example")], port: port)
            let decision = Case.decide(site, under: Case.policy(scopes: [scope]))
            #expect((decision.reason == .never) == isStopped, "\(port)")
        }
    }

    /// The fault: the weaker match by a claimed name takes the place of the one by the address.
    @Test func `an address in a list counts in full beside a claimed name that is there too`() {
        let scope = Case.scope(mayReach: [Case.host("claimed.example"), .address(SignalCase.elsewhere)])
        let site = Fixture.destination(
            [Fixture.name("claimed.example", .tlsClientHello)],
            address: SignalCase.elsewhere
        )
        let decision = Case.decide(site, under: Case.policy(scopes: [scope]))
        #expect(decision.answer == Answer(verdict: .pass, reason: .inScope))
    }
}
