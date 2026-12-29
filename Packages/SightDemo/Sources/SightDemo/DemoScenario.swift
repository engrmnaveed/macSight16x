// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet

/// The copy guide's sample day (`docs/design/copy-guide.md` §8): its actors, their processes, their
/// connections, the services those reach and the amounts they carry.
///
/// Built from the moment the guide calls "now" (10:02), which the caller passes in; nothing here reads a
/// clock or anything about the Mac it runs on. The same `now` gives the same day, identifiers included.
/// The day runs from midnight to "now"; nothing happens after it.
public struct DemoScenario: Sendable, Equatable {
    /// The account the sample person's processes run as. Processes of any other account are not theirs.
    public static let personUserID = SampleDay.personUserID

    /// The moment the guide calls "now": Wednesday, 10:02.
    public let now: Date

    /// Midnight at the start of the sample day, 10 hours 2 minutes before `now`.
    public let dayStart: Date

    /// Who is behind the sample processes, each in one session: an actor that has two is here twice, under one
    /// identifier.
    public let actors: [DemoActor]

    /// The services the sample connections reach, and the one destination that stands for what is not kept.
    public let destinations: [DemoDestination]

    /// Every sample process as it stands at `now`, including those that have exited.
    public let processes: [ObservedProcess]

    /// Every sample connection of the day as it stands at `now`, including those that have ended. These are the
    /// provider's records, so a browser's says where it went; `destination(of:)` says that it is not kept.
    public let connections: [ObservedConnection]

    /// The tables it was made of, for what else is read from them.
    let tables: SampleTables

    let processLives: [ProcessLife]
    let connectionLives: [ConnectionLife]
    let processChanges: [Timed<ProcessEvent>]
    let connectionChanges: [Timed<ConnectionEvent>]
    private let actorOfProcess: [ProcessKey: Int]
    private let destinationOfConnection: [ConnectionID: Int]
    /// What the sample tables state about each connection beyond its record, for the timeline's inputs.
    let connectionOrigins: [ConnectionID: ConnectionOrigin]

    /// Builds the sample day around the given "now".
    public init(now: Date) {
        self.init(now: now, tables: SampleTables())
    }

    /// Builds a day of other tables than the guide's around the given "now".
    init(now: Date, tables: SampleTables) {
        let builder = SampleDayBuilder(now: now, tables: tables)
        self.now = now
        self.tables = tables
        dayStart = builder.dayStart
        processLives = builder.processLives
        actors = builder.actors()
        destinations = builder.destinations
        let traffic = builder.connectionLives()
        connectionLives = traffic.map(\.life)
        processes = processLives.map(\.final)
        connections = connectionLives.map(\.final)
        processChanges = DemoReplay.inTimeOrder(processLives.flatMap(\.changes))
        connectionChanges = DemoReplay.inTimeOrder(connectionLives.flatMap(\.changes))

        var actorOfProcess: [ProcessKey: Int] = [:]
        for (index, actor) in actors.enumerated() {
            for process in actor.processes {
                actorOfProcess[process] = index
            }
        }
        self.actorOfProcess = actorOfProcess
        destinationOfConnection = Dictionary(
            traffic.map { ($0.life.final.id, $0.destination) },
            uniquingKeysWith: { first, _ in first }
        )
        connectionOrigins = Dictionary(
            traffic.map { ($0.life.final.id, $0.origin) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    /// When the sample person last looked at the Now page, 09:43, which its "Since you last looked" goes by. Made up,
    /// like the rest of the day: demo mode tells nothing of when anybody looks at it.
    public var lastLook: Date {
        dayStart.addingTimeInterval(TimeInterval(SampleDay.lastLook))
    }

    /// The guide's "now" on the sample day, Wednesday 2 December 2026 at 10:02, in the given time zone, so
    /// clock times read as the guide writes them.
    public static func sampleNow(in timeZone: TimeZone) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = DateComponents(year: 2026, month: 12, day: 2, hour: 10, minute: 2)
        // 2 December 2026 10:02 UTC, for a calendar that cannot place the date.
        return calendar.date(from: parts) ?? Date(timeIntervalSince1970: 1_796_205_720)
    }

    /// The actor behind a process, or `nil` for a process that is not in the sample day.
    public func actor(of process: ProcessKey) -> DemoActor? {
        actorOfProcess[process].map { actors[$0] }
    }

    /// The service a connection reaches, or what stands for it when it is not kept; `nil` for a connection that is not
    /// in the sample day.
    public func destination(of connection: ConnectionID) -> DemoDestination? {
        destinationOfConnection[connection].map { destinations[$0] }
    }

    /// What a stream that starts at `time` reports first: every connection open at that moment.
    func connectionsOpen(at time: Date) -> [ConnectionEvent] {
        connectionLives.filter { $0.isOpen(at: time) }.map { .appeared($0.record(at: time)) }
    }

    /// What a stream that starts at `time` reports first: every process running at that moment.
    func processesRunning(at time: Date) -> [ProcessEvent] {
        processLives.filter { $0.isRunning(at: time) }.map { .appeared($0.record(at: time)) }
    }
}
