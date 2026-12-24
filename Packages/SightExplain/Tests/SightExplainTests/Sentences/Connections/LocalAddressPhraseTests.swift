// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// An address with no name that is of a local network says so in a sentence, and says no more than the address does:
/// a link-local one is on a local network, a private one on a private network, and neither says whose, or that it is
/// another device's, since it may be this Mac's or a virtual machine's on it. Any other reads as before.
struct LocalAddressPhraseTests {
    /// An address, and where a sentence says it is.
    struct Case: Sendable, CustomTestStringConvertible {
        let address: InternetAddress
        let phrase: String

        var testDescription: String {
            phrase
        }
    }

    static let local: [Case] = [
        Case(address: .ipv4(169, 254, 7, 12), phrase: "an address on a local network (169.254.7.12)"),
        Case(
            address: .ipv6(high: 0xFE80_0000_0000_0000, low: 0x12),
            phrase: "an address on a local network (fe80::12)"
        ),
        // The one this Mac's own loopback interface holds, which the address alone does not tell apart.
        Case(address: .ipv6(high: 0xFE80_0000_0000_0000, low: 1), phrase: "an address on a local network (fe80::1)"),
        Case(address: .ipv4(10, 0, 0, 7), phrase: "an address on a private network (10.0.0.7)"),
        Case(address: .ipv4(172, 16, 0, 7), phrase: "an address on a private network (172.16.0.7)"),
        Case(address: .ipv4(192, 168, 1, 20), phrase: "an address on a private network (192.168.1.20)"),
        Case(
            address: .ipv6(high: 0xFD12_3456_789A_0000, low: 1),
            phrase: "an address on a private network (fd12:3456:789a::1)"
        ),
    ]

    /// Addresses that a hasty reader could take for the person's own network.
    static let others: [InternetAddress] = [
        .ipv4(100, 64, 0, 1), .ipv4(172, 32, 0, 1), .ipv4(224, 0, 0, 251), .ipv4(203, 0, 113, 42),
        .ipv6(high: 0x2001_0DB8_0000_0000, low: 1), .ipv6(high: 0xFF02_0000_0000_0000, low: 0xFB),
    ]

    private static func burst(_ address: InternetAddress, _ reason: UnknownReason) throws -> Burst {
        try Bursts.make(
            subject: Subjects.registered("Claude Code"),
            destination: Places.address(address, reason),
            bytes: .unknown(.notReported)
        )
    }

    @Test(arguments: local, [UnknownReason.notCovered, .notReported])
    func `an address of a local network says so, whether names are covered or not`(
        _ place: Case,
        _ reason: UnknownReason
    ) throws {
        let burst = try Self.burst(place.address, reason)
        #expect(Words.text(burst) == "Claude Code talked to \(place.phrase).")
        #expect(Words.text(burst, .inspect) == "Claude Code talked to \(place.phrase).")
        #expect(Words.text(burst, .detail) == "Talked to an address")
    }

    @Test(arguments: others)
    func `any other address reads as before, a carrier's shared range among them`(_ address: InternetAddress) throws {
        let text = address.sentenceText
        let notCovered = try Self.burst(address, .notCovered)
        #expect(Words.text(notCovered) == "Claude Code talked to an address Sight can't name yet (\(text)).")
        let hidden = try Self.burst(address, .notReported)
        #expect(Words.text(hidden) == "Claude Code talked to an address Sight doesn't recognize (\(text)).")
    }

    @Test(arguments: [InternetAddress.ipv4(127, 0, 0, 1), .ipv6(high: 0, low: 1)])
    func `a loopback address given as an address is this Mac all the same`(_ address: InternetAddress) throws {
        for reason in [UnknownReason.notCovered, .notReported] {
            #expect(try Words.text(Self.burst(address, reason)) == "Claude Code talked to a program on this Mac.")
        }
    }

    @Test func `a stopped line and a held one say it too`() throws {
        let agent = try Subjects.registered("Claude Code")
        let destination = try Places.address(.ipv4(192, 168, 1, 20))
        let stopped = Bursts.make(subject: agent, destination: destination, line: .stopped(reason: .lockdown))
        #expect(Words.text(stopped) == """
        Stopped: Claude Code tried to reach an address on a private network (192.168.1.20). It's outside its scope.
        """)
        let held = Bursts.make(subject: agent, destination: destination, line: Bursts.hold(.waiting), open: 1)
        #expect(try #require(Words.text(held)).contains(" an address on a private network (192.168.1.20). "))
    }

    @Test func `a name the program gave stays a claim beside it`() throws {
        let burst = try Bursts.make(
            subject: Subjects.registered("Claude Code"),
            destination: Places.address(.ipv4(192, 168, 1, 20), claim: "printer.example"),
            bytes: .unknown(.notReported)
        )
        #expect(Words.text(burst) == "Claude Code talked to an address on a private network (192.168.1.20).")
        #expect(Words.text(burst, .inspect) == """
        Claude Code talked to an address on a private network (192.168.1.20). Its first connection sent the name \
        printer.example, which Sight can't confirm.
        """)
    }

    @Test func `another account's connection stays its address alone`() throws {
        let burst = try Bursts.make(
            subject: BurstGrouperOtherAccountTests.other("sync-helper"),
            destination: Places.address(.ipv4(169, 254, 7, 12)),
            bytes: .unknown(.notReported)
        )
        #expect(Words.text(burst) == "sync-helper, in another account on this Mac, talked to 169.254.7.12.")
    }

    /// The address says which kind of network it is of and nothing else: not whose, not that another device holds it,
    /// and not how near or how safe it is.
    @Test func `the words claim no more than the address says`() {
        for key in [ConnectionPhrase.addressOnLocalNetwork, .addressOnPrivateNetwork] {
            let words = key.text("192.168.1.20").lowercased()
            for claim in ["your", "device", "safe", "trust", "secure", "home", "nearby", "known", "recogni"] {
                #expect(!words.contains(claim), "\(claim)")
            }
        }
    }
}
