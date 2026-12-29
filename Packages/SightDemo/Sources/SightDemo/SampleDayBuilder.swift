// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet

/// One sample connection as the builder makes it: its life, the position of the destination it reaches, and what the
/// tables state about it beyond its record.
struct SampleConnection {
    let life: ConnectionLife
    let destination: Int
    let origin: ConnectionOrigin
}

/// Turns the sample day's tables into records, placed on the day of a given "now".
struct SampleDayBuilder {
    let now: Date
    let dayStart: Date
    let processLives: [ProcessLife]
    let destinations: [DemoDestination]
    private let tables: SampleTables
    private let keys: [SampleProcess: ProcessKey]

    init(now: Date, tables: SampleTables) {
        self.now = now
        self.tables = tables
        dayStart = now.addingTimeInterval(-TimeInterval(SampleDay.now))
        let dayStart = dayStart
        let keys = Dictionary(
            tables.processes.map { row in
                (row.role, ProcessKey(pid: row.pid, startMicroseconds: Self.microseconds(row.start, from: dayStart)))
            },
            uniquingKeysWith: { first, _ in first }
        )
        self.keys = keys
        processLives = tables.processes.map { Self.life(of: $0, keys: keys, dayStart: dayStart, now: now) }
        destinations = SampleDay.services.enumerated().map { index, service in
            let row = SampleDay.row(for: service)
            return DemoDestination(
                id: DestinationID(rawValue: DemoIdentifier.uuid(.destination, index)),
                service: row.name,
                category: row.category,
                isNewToday: row.isNewToday
            )
        }
    }

    /// A moment of the sample day as a date.
    func date(_ seconds: Int) -> Date {
        dayStart.addingTimeInterval(TimeInterval(seconds))
    }

    /// The process that plays a part. Every part has a row, so a missing one is a broken table.
    func key(_ role: SampleProcess) -> ProcessKey {
        keys[role] ?? ProcessKey(pid: 0, startMicroseconds: 0)
    }

    /// Each row's actor. Rows of one name are one actor in several sessions, so they have the identifier of the first.
    func actors() -> [DemoActor] {
        tables.actors.enumerated().map { index, row in
            let first = tables.actors.firstIndex { $0.name == row.name } ?? index
            let activity: DemoActor.Activity = switch row.activity {
            case .working: .working
            case let .idle(since): .idle(since: date(since))
            case .alwaysOn: .alwaysOn(since: key(row.processes.first ?? .macOS).startDate)
            case .notTracked: .notTracked
            }
            return DemoActor(
                id: ActorID(rawValue: DemoIdentifier.uuid(.actor, first)),
                name: ObservedString(row.name),
                kind: row.kind,
                project: row.project.map(ObservedString.init),
                activity: activity,
                processes: row.processes.map(key)
            )
        }
    }

    /// Every sample connection, with the position of the destination it reaches and what the tables state about it. A
    /// browser's record says where it went, as a provider reports it, and its destination is the one that stands for
    /// what is not kept.
    func connectionLives() -> [SampleConnection] {
        var lives: [SampleConnection] = []
        for row in tables.traffic {
            let keepsDestinations = SampleDay.keepsDestinations(of: row.process, in: tables.actors)
            let service = keepsDestinations ? row.service : .notKept
            let destination = SampleDay.services.firstIndex(of: service) ?? 0
            for position in 0 ..< row.count {
                let origin = ConnectionOrigin(
                    index: lives.count,
                    policy: row.policy,
                    isFirstContact: row.isFirstContact && position == 0,
                    isSampled: row.isSampled
                )
                let life = connection(position, of: row, index: lives.count)
                lives.append(SampleConnection(life: life, destination: destination, origin: origin))
            }
        }
        return lives
    }

    /// One connection of a row: its place in the run sets its start and its share of the bytes.
    private func connection(_ position: Int, of row: TrafficRow, index: Int) -> ConnectionLife {
        let isLast = position == row.count - 1
        let span = (row.last ?? row.first) - row.first
        let start = row.first + span * position / max(row.count - 1, 1)
        let reported = start + row.length
        let end = row.staysOpen && isLast ? nil : reported
        let count = UInt64(row.count)
        let bytes = ByteCounts(
            sent: row.sent / count + (isLast ? row.sent % count : 0),
            received: row.received / count + (isLast ? row.received % count : 0)
        )
        let local = row.remote.address == .ipv4(127, 0, 0, 1) ? row.remote.address : SampleDay.thisMac
        let hostName: Observed<ObservedHostName> = row.host.map {
            .known(ObservedHostName(name: ObservedString($0), source: .flow))
        } ?? .unknown(.notReported)
        let record = ObservedConnection(
            id: ConnectionID(rawValue: DemoIdentifier.uuid(.connection, index)),
            source: .demo,
            process: .known(key(row.process(at: position))),
            transport: .tcp,
            local: .known(Endpoint(address: local, port: UInt16(clamping: 49152 + index))),
            remote: .known(row.remote),
            direction: .known(.outbound),
            hostName: hostName,
            bytes: .known(bytes),
            firstSeen: date(start),
            firstSeenIsStart: true,
            lastSeen: end.map(date) ?? now,
            end: end.map { ConnectionEnd(time: date($0), isExact: true) }
        )
        return ConnectionLife(final: record, reported: date(reported))
    }

    private static func life(
        of row: ProcessRow,
        keys: [SampleProcess: ProcessKey],
        dayStart: Date,
        now: Date
    ) -> ProcessLife {
        let key = keys[row.role] ?? ProcessKey(pid: 0, startMicroseconds: 0)
        let exit = row.exit.map { ProcessExit(time: dayStart.addingTimeInterval(TimeInterval($0)), isExact: true) }
        let record = ObservedProcess(
            key: key,
            source: .demo,
            parent: row.parent.flatMap { keys[$0] }.map { .known($0) } ?? .unknown(.notReported),
            ownerUserID: .known(row.ownedBySystem ? 0 : SampleDay.personUserID),
            executablePath: .unknown(.notReported),
            name: row.name.map { .known(ObservedString($0)) } ?? .unknown(.notReported),
            signing: .unknown(.notReported),
            workingDirectory: .unknown(.notReported),
            responsible: .known(row.responsible.flatMap { keys[$0] } ?? key),
            firstSeen: key.startDate,
            lastSeen: exit?.time ?? now,
            exit: exit
        )
        return ProcessLife(final: record)
    }

    /// A moment of the sample day in whole microseconds since 1970, as a process key holds its start. A "now"
    /// too far out to hold gives 1970.
    private static func microseconds(_ seconds: Int, from dayStart: Date) -> Int64 {
        let time = dayStart.addingTimeInterval(TimeInterval(seconds)).timeIntervalSince1970
        return Int64(exactly: (time * 1_000_000).rounded()) ?? 0
    }
}
