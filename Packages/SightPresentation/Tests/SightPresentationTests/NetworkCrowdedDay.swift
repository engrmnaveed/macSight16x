// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
@testable import SightPresentation
import Testing

/// A made-up day of addresses with every kind of row a list by program has before it folds (views.md §15.9), for what
/// the sample day does not have: a program with more addresses than an open row lists, one left over from a session,
/// addresses of a local network, connections whose place is not kept, five programs at one of this Mac's ports, more
/// programs at one address than a place names, more than show before "Show all", and another account's places.
///
/// Each subject has an identifier that a test can read, since which programs a crowded place names goes by them.
@MainActor
enum NetworkCrowdedDay {
    /// The address every program of the crowd connected to, and Claude Code with them.
    static let shared: UInt8 = 53

    /// One more than a place names, Claude Code counted, and two more.
    static let crowd = 34

    static func inputs() throws -> [BurstGrouper.Input] {
        try agents() + apps() + crowded() + local() + another()
    }

    // MARK: Who

    private static func identifier(_ number: Int) throws -> ActorID {
        let digits = String(number)
        let text = "00000000-0000-0000-0000-" + String(repeating: "0", count: 12 - digits.count) + digits
        return try ActorID(rawValue: #require(UUID(uuidString: text)))
    }

    static func app(_ number: Int, _ name: String, account: Subject.Account = .person) throws -> Subject {
        try Subject(
            id: identifier(number), session: nil, kind: account == .person ? .app : .program,
            name: .observed(ObservedString(name)),
            basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: nil), account: account
        )
    }

    /// Claude Code as the registry names it, in a session that is running or has ended.
    private static func claudeCode(isRunning: Bool = true) throws -> Subject {
        let registry = try #require(ActivityDemoTests.registry, "the bundled registry was refused")
        let entry = try #require(registry.entries.first { $0.name.untrusted == "Claude Code" })
        return try Subject(
            id: identifier(1), session: SessionID(), kind: .agent, name: .registered(entry),
            basis: Subject.Basis(strength: .observed, rule: .codeSignature, sessionRootRunning: .known(isRunning))
        )
    }

    /// A bot the registry does not have.
    private static func bot() throws -> Subject {
        try Subject(
            id: identifier(2), session: SessionID(), kind: .bot, name: .observed(ObservedString("OpenClaw")),
            basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: .known(true))
        )
    }

    // MARK: Where

    static func address(_ address: InternetAddress) -> Destination {
        Destination(
            naming: .address(address, nameUnknown: .notCovered), claim: nil, category: nil, ownerKnown: false
        )
    }

    /// Connections of a program, each first seen at `first` and last seen at a time of its own, or open still.
    private static func connections(
        by subject: Subject, from first: Date, _ places: [(Destination, Date?)]
    ) throws -> [BurstGrouper.Input] {
        try places.map { place, last in
            try NetworkProgramsTests.connection(by: subject, to: place, from: first, until: last)
        }
    }

    // MARK: The programs

    private static func agents() throws -> [BurstGrouper.Input] {
        let running = try claudeCode()
        let many = (UInt8(1) ... 120).map { last in
            (address(.ipv4(203, 0, 113, last)), last == 1 ? nil : NetworkDay.at(9, 58))
        }
        let notKept = try NetworkProgramsTests.connection(
            by: running, to: .notKept, from: NetworkDay.at(9, 0), until: NetworkDay.at(9, 1)
        )
        let few = (UInt8(1) ... 4).map { (address(.ipv4(192, 0, 2, $0)), Optional(NetworkDay.at(9, 59))) }
        // The same agent as the first row's, in a session that has ended.
        let left = try claudeCode(isRunning: false)
        let long = InternetAddress.ipv6(high: 0x2001_0DB8_85A3_0000, low: 0x0000_8A2E_0370_7334)
        return try connections(by: running, from: NetworkDay.at(8, 0), many) + [notKept]
            + connections(by: bot(), from: NetworkDay.at(8, 10), few)
            + connections(by: left, from: NetworkDay.at(8, 20), [
                (address(long), NetworkDay.at(9, 31)),
                (address(.ipv4(198, 51, 100, 10)), NetworkDay.at(9, 30)),
            ])
    }

    private static func apps() throws -> [BurstGrouper.Input] {
        let mine = InternetAddress.ipv6(high: 0xFD12_3456_789A_1C2A, low: 0x33FF_FE44_5566_7788)
        let link = InternetAddress.ipv6(high: 0xFE80_0000_0000_0000, low: 0x1C2A_33FF_FE44_5566)
        let mail = try connections(by: app(3, "Mail"), from: NetworkDay.at(8, 30), [
            (address(.ipv4(192, 168, 1, 20)), nil), (address(mine), NetworkDay.at(9, 40)),
            (address(.ipv4(198, 51, 100, 11)), NetworkDay.at(9, 35)),
        ])
        let music = try connections(by: app(4, "Music"), from: NetworkDay.at(8, 31), [
            (address(link), NetworkDay.at(9, 20)), (address(.ipv4(198, 51, 100, 12)), NetworkDay.at(9, 15)),
        ])
        // Each with one address, a minute after the one before, which is their order.
        let rest = try ["Xcode", "Slack", "Spotify", "Calendar", "Notes", "Photos", "Reminders"].enumerated()
            .flatMap { place, name in
                try connections(by: app(5 + place, name), from: NetworkDay.at(8, 32 + place), [
                    (address(.ipv4(198, 51, 100, UInt8(20 + place))), NetworkDay.at(9, place)),
                ])
            }
        return mail + music + rest
    }

    /// The programs that connected to one address and to no other, later than every other's first connection.
    private static func crowded() throws -> [BurstGrouper.Input] {
        try (0 ..< crowd).flatMap { place in
            try connections(by: app(100 + place, "program-\(place)"), from: NetworkDay.at(9, 0, place), [
                (address(.ipv4(203, 0, 113, shared)), NetworkDay.at(9, 5)),
            ])
        }
    }

    /// Five programs at one of this Mac's ports, one of them connected still.
    private static func local() throws -> [BurstGrouper.Input] {
        let users = try [claudeCode(), app(3, "Mail"), app(4, "Music"), app(5, "Xcode"), app(6, "Slack")]
        return try users.enumerated().flatMap { place, user in
            try connections(by: user, from: NetworkDay.at(9, 10, place), [
                (NetworkProgramsTests.port(5432), place == 1 ? nil : NetworkDay.at(9, 50)),
            ])
        }
    }

    private static func another() throws -> [BurstGrouper.Input] {
        let theirs = try app(200, "program-x", account: .another)
        return try connections(by: theirs, from: NetworkDay.at(9, 20), (UInt8(1) ... 3).map {
            (address(.ipv4(192, 0, 2, 200 + $0)), NetworkDay.at(9, 21))
        })
    }
}
