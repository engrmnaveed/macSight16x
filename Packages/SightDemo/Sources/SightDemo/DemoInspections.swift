// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightExplain
import SightNet
import SightPolicy

/// The sample day's connections as the connection inspector reads them: a destination's connections, newest first, and
/// one connection's inspection, each as they stood at a moment of the day.
///
/// An inspection says what the sample tables hold and no more: the sample processes have no path and no signature
/// (the copy guide gives none, and none is invented: hard rule 8), a session that began before the day has no start
/// here, and a destination seen before has no date, since the day does not go back that far.
///
/// **Where a browser's connections went is in neither** (`../decisions.md` #98). They are the one list of what is not
/// kept (`Destination.notKept`), and an inspection of one has its process, its times and its amounts, and neither end's
/// address. Which sample app is a browser is the actors' table's to say (`ActorRow.isBrowser`), and it is read here
/// from what `DemoActivity` made of it: a destination that is not kept.
///
/// The connections are read once, when it is made, into one list for each destination. A question then finds its moment
/// in that list by halving and reads back from there to its limit, so it costs what it shows, never the day.
public struct DemoInspections: Sendable {
    /// The most connections one list gives, whatever limit is asked for.
    public static let mostConnections = 200

    /// A connection as it stood from each moment the stream reported a change of it, in time order.
    private struct Life {
        var versions: [(from: Date, record: ConnectionActivity)]

        /// The connection as the stream had reported it by a moment, or `nil` when it had not.
        func record(through moment: Date) -> ConnectionActivity? {
            versions.last { $0.from <= moment }?.record
        }
    }

    /// A connection and when it was first seen, for one destination's list.
    private struct Sighting {
        let id: ConnectionID
        let firstSeen: Date
    }

    /// Where a connection went, by its identity alone.
    private enum FarEnd: Hashable {
        case service(ServiceKey)
        case host(HostName)
        case address(InternetAddress)
        case thisMac(Observed<UInt16>)
        case notKept

        init(_ destination: Destination) {
            self = switch destination.naming {
            case let .service(key, _, _): .service(key)
            case let .host(bound): .host(bound.host)
            case let .address(address, _): .address(address.ipv4MappedAsIPv4)
            case let .thisMac(_, port): .thisMac(port)
            case .notKept: .notKept
            }
        }
    }

    /// Which list a connection is in: where it went, and under whose account. Another account's connections are never
    /// in one list with the person's (`../decisions.md` #62 a).
    private struct Place: Hashable {
        let end: FarEnd
        let account: Subject.Account

        init(_ destination: Destination, _ account: Subject.Account) {
            end = FarEnd(destination)
            self.account = account
        }
    }

    private let scenario: DemoScenario
    private let activity: DemoActivity
    private let lives: [ConnectionID: Life]
    private let observed: [ConnectionID: ObservedConnection]
    /// Each destination's connections, oldest first. A browser's are all in the one that is not kept.
    private let places: [Place: [Sighting]]
    private let table: SampleProcesses

    /// Reads the sample day once. `activity` must be made of `scenario`.
    public init(scenario: DemoScenario, activity: DemoActivity) {
        self.scenario = scenario
        self.activity = activity
        observed = Dictionary(scenario.connections.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        table = SampleProcesses(scenario.processes)
        var lives: [ConnectionID: Life] = [:]
        var order: [ConnectionID] = []
        for case let .connection(record) in activity.inputs(through: scenario.now) {
            let version = (from: record.end?.time ?? record.lastSeen, record: record)
            if lives[record.id] == nil {
                order.append(record.id)
                lives[record.id] = Life(versions: [version])
            } else {
                lives[record.id]?.versions.append(version)
            }
        }
        // The stream reports a connection when it is first seen, so `order` is oldest first.
        var places: [Place: [Sighting]] = [:]
        for id in order {
            guard let record = lives[id]?.versions.last?.record else { continue }
            places[Place(record.destination, record.subject.account), default: []]
                .append(Sighting(id: id, firstSeen: record.firstSeen))
        }
        self.lives = lives
        self.places = places
    }

    /// The connections to a destination that had been seen by `moment`, newest first, no more than `limit`: those of
    /// the person's own account, or another account's alone. A browser's are listed for `Destination.notKept` alone.
    public func connections(
        to destination: Destination,
        of account: Subject.Account = .person,
        through moment: Date,
        limit: Int
    ) -> [ConnectionActivity] {
        let all = places[Place(destination, account)] ?? []
        let seen = all.prefix(Self.count(of: all, seenBy: moment))
        return seen.suffix(min(max(0, limit), Self.mostConnections)).reversed()
            .compactMap { lives[$0.id]?.record(through: moment) }
    }

    /// How many of a destination's connections, oldest first, had been seen by a moment, found by halving.
    private static func count(of sightings: [Sighting], seenBy moment: Date) -> Int {
        var low = 0
        var high = sightings.count
        while low < high {
            let middle = (low + high) / 2
            if sightings[middle].firstSeen <= moment {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low
    }

    /// The gaps in observing known by `moment`, in time order, which an inspection at that moment is worded with
    /// (`InspectorContent`): those the timeline's inputs hold, so that a row and the inspector are given the same.
    public func gaps(through moment: Date) -> [StreamGap] {
        activity.gaps(through: moment)
    }

    /// One connection's inspection as it stood at `moment`, or `nil` for a connection that had not been seen by then.
    /// The scenario has the far end of a browser's and the end on this Mac, as a live provider does; neither is given.
    public func inspect(_ id: ConnectionID, through moment: Date) throws(InspectionRefusal) -> ConnectionInspection? {
        guard let connection = lives[id]?.record(through: moment) else { return nil }
        let isKept = connection.destination.naming != .notKept
        let record = observed[id]
        let notKnown = Observed<Date>.unknown(.notReported)
        return try ConnectionInspection(
            connection: connection,
            isBrowsers: .known(!isKept),
            local: (isKept ? record?.local : nil) ?? .unknown(.notReported),
            transport: record.map { .known($0.transport) } ?? .unknown(.notReported),
            processes: processes(of: record),
            actorProcess: record.flatMap { Self.actor(of: $0, in: scenario) }?.processes.first,
            session: session(of: connection.subject, through: moment),
            owner: owner(of: connection.destination),
            firstSightings: ConnectionInspection.FirstSightings(forActor: notKnown, forMac: notKnown),
            hold: Self.hold(of: connection)
        )
    }

    /// The actor behind a connection's process.
    private static func actor(of record: ObservedConnection, in scenario: DemoScenario) -> DemoActor? {
        guard case let .known(process) = record.process else { return nil }
        return scenario.actor(of: process)
    }

    /// The process that made a connection and the ones above it. Another account's program is in no sample table.
    private func processes(of record: ObservedConnection?) -> Observed<ProcessChain> {
        guard case let .known(key) = record?.process, let chain = ProcessChain(of: key, in: table) else {
            return .unknown(.notReported)
        }
        return .known(chain)
    }

    /// The start of a subject's session, not known for one that began before the day.
    private func session(of subject: Subject, through moment: Date) -> Observed<SessionStart>? {
        guard let session = subject.session else { return nil }
        let start = activity.sessionStarts(through: moment).first { $0.subject.session == session }
        return start.map { .known($0) } ?? .unknown(.notReported)
    }

    /// The owner the demo's knowledge base names for a service.
    private func owner(of destination: Destination) -> ServiceOwner? {
        guard destination.ownerKnown, case let .service(key, _, _) = destination.naming else { return nil }
        return activity.knowledgeBase.services.first { $0.key.rawValue == key.rawValue }.map(ServiceOwner.init)
    }

    /// The times of the sample hold, which held its connection from its start to its end.
    private static func hold(of connection: ConnectionActivity) throws(InspectionRefusal)
        -> ConnectionInspection.HoldSpan?
    {
        guard let hold = connection.hold else { return nil }
        let end: Observed<Date>? = hold.outcome == .waiting
            ? nil
            : connection.end.map { .known($0.time) } ?? .unknown(.notReported)
        return try ConnectionInspection.HoldSpan(start: .known(connection.firstSeen), end: end)
    }
}

/// The sample processes, by their whole keys.
private struct SampleProcesses: ProcessTable {
    private let records: [ProcessKey: ObservedProcess]

    init(_ processes: [ObservedProcess]) {
        records = Dictionary(processes.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
    }

    func process(_ key: ProcessKey) -> ObservedProcess? {
        records[key]
    }
}
