// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightExplain
import SightNet

/// A made-up day that Sight saw only by looking at intervals: addresses alone, of 28 programs, three of them agents
/// with a session each. For the tests of a day of many lines, which the sample day is not.
struct LookedDay {
    /// Midnight of the sample day, whose clock and names the day has.
    static let start = ActivityDemoTests.scenario.dayStart

    /// The names of the day's programs: names of the copy guide, then made-up ones.
    static let names = [
        "Claude Code", "Cursor", "Codex", "Mail", "Slack", "Spotify", "Xcode", "Calendar", "Notes", "Messages",
    ] + (11 ... 28).map { "Example \($0)" }

    /// The names as an hour lists them: the agents first, each kind by its names.
    static let listed = ["Claude Code", "Codex", "Cursor"] + names.dropFirst(3).sorted()

    let subjects: [Subject]

    init() throws {
        subjects = try Self.names.enumerated().map { place, name in
            try Self.subject(name, isAgent: place < 3)
        }
    }

    static func moment(_ minute: Double) -> Date {
        start.addingTimeInterval(minute * 60)
    }

    static func subject(_ name: String, isAgent: Bool) throws -> Subject {
        let entry = isAgent ? ActivityDemoTests.registry?.entries.first { $0.name.untrusted == name } : nil
        return try Subject(
            id: ActorID(rawValue: UUID()), session: isAgent ? SessionID(rawValue: UUID()) : nil,
            kind: isAgent ? .agent : .app,
            name: entry.map(Subject.Name.registered) ?? .observed(ObservedString(name)),
            basis: .init(
                strength: .observed, rule: entry == nil ? nil : .codeSignature,
                sessionRootRunning: isAgent ? .known(true) : nil
            )
        )
    }

    /// Whether a program is connected in an hour: each rests one hour in three, so no two hours that follow each other
    /// have the same programs.
    static func isSeen(_ program: Int, inHour hour: Int) -> Bool {
        (program + hour) % 3 != 0
    }

    /// The day up to a minute: each program connected for half a minute, three times in each hour it is seen in, to
    /// two addresses of its own.
    func inputs(through end: Double) throws -> [BurstGrouper.Input] {
        var inputs: [BurstGrouper.Input] = []
        for minute in stride(from: 0, to: end - 1, by: 20) {
            for (program, subject) in subjects.enumerated() where Self.isSeen(program, inHour: Int(minute / 60)) {
                // Some seconds apart, so that no two lines have one time.
                let first = minute + Double(program) / 60
                let place = UInt8(program * 2 + Int(minute / 20) % 2 + 1)
                try inputs.append(Self.connection(
                    ConnectionID(rawValue: UUID()), of: subject, to: place, seen: first ... first + 0.5, isOver: true
                ))
            }
        }
        return inputs + Self.looks + [Self.watermark(end)]
    }

    static let looks: [BurstGrouper.Input] = LookedOnly(from: start, to: nil, interval: .seconds(5))
        .map { [.lookedOnly($0)] } ?? []

    static func watermark(_ minute: Double) -> BurstGrouper.Input {
        .watermark(Watermark(
            connections: .known(moment(minute)),
            processes: .known(moment(minute)),
            now: moment(minute)
        ))
    }

    /// A connection to 198.51.100.`place` as looks give it: first and last seen at minutes of the day, and over or not.
    /// One that is over was found gone at the next look.
    static func connection(
        _ id: ConnectionID, of subject: Subject, to place: UInt8, seen: ClosedRange<Double>, isOver: Bool
    ) throws -> BurstGrouper.Input {
        try connection(id, of: subject, to: place, seen: seen, goneAt: isOver ? seen.upperBound + 5.0 / 60 : nil)
    }

    /// The same, found gone at a minute of the day, or not over.
    static func connection(
        _ id: ConnectionID, of subject: Subject, to place: UInt8, seen: ClosedRange<Double>, goneAt gone: Double?
    ) throws -> BurstGrouper.Input {
        let address = InternetAddress.ipv4(198, 51, 100, place)
        return try .connection(ConnectionActivity(
            id: id,
            subject: subject,
            tool: .subjectItself,
            destination: Destination(
                naming: .address(address, nameUnknown: .notCovered), claim: nil, category: nil, ownerKnown: false
            ),
            remote: .known(Endpoint(address: address, port: 443)),
            direction: .known(.outbound),
            bytes: .unknown(.notCovered),
            firstSeen: moment(seen.lowerBound),
            firstSeenIsStart: false,
            lastSeen: moment(seen.upperBound),
            end: gone.map { ConnectionEnd(time: moment($0), isExact: false) },
            firstContact: ConnectionActivity.FirstContact(
                forActor: .unknown(.notCovered), forMac: .unknown(.notCovered)
            ),
            verdict: nil,
            reason: nil,
            hold: nil,
            coverage: ProviderCapabilities.sampling.coverage,
            interval: .seconds(5)
        ))
    }
}
