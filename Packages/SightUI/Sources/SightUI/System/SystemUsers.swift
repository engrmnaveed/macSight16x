// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// One app or lone process in a panel's list of the apps that use the most: its name and one figure, in the unit of
/// the list's measure (CPU share, memory, disk rate or watts).
public struct SystemPanelUser: Sendable, Codable, Hashable, Identifiable {
    /// What the row is: an app by its bundle's path, or one process outside any app. Only an identity.
    public let id: ProcessList.RowID

    /// The app's folder name, or the process's name. Untrusted: shown only through `ObservedText`.
    public let name: Observed<ObservedString>

    /// The figure the list is ranked by. Unknown before a process's first rate.
    public let figure: Observed<Double>

    /// Makes a row.
    public init(id: ProcessList.RowID, name: Observed<ObservedString>, figure: Observed<Double>) {
        self.id = id
        self.name = name
        self.figure = figure
    }
}

/// A panel's list of the apps that use the most of one thing (B16: the top three), in one fixed order.
public struct SystemUserList: Sendable, Codable, Hashable {
    /// The most rows a panel lists.
    public static let maximumRows = 3

    /// What the figures are, which sets their unit.
    public enum Measure: String, Sendable, Codable, Hashable, CaseIterable {
        /// CPU as a share of the whole Mac's, from 0 to 1.
        case cpu
        /// Physical memory in use, in bytes.
        case memory
        /// Bytes read plus bytes written, per second.
        case disk
        /// The CPU's energy for the process, in watts.
        case power

        /// How the figure is written.
        var figure: SystemFigure {
            switch self {
            case .cpu: .cpu
            case .memory: .memory
            case .disk: .diskRate
            case .power: .power
            }
        }
    }

    /// What the figures are.
    public let measure: Measure

    /// The rows in the order they are shown: the largest figure first, a figure that cannot be right or is not known
    /// last, ties by shown name and then by id; at most `maximumRows`.
    public let rows: [SystemPanelUser]

    /// Makes a list, putting the rows in order and dropping those past `maximumRows`.
    public init(measure: Measure, rows: [SystemPanelUser]) {
        self.measure = measure
        self.rows = Array(
            SystemRanking.ranked(rows, figure: measure.figure, value: \.figure, name: \.name, id: \.id)
                .prefix(Self.maximumRows)
        )
    }

    /// Decodes a list and keeps the initializer's rules.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            measure: container.decode(Measure.self, forKey: .measure),
            rows: container.decode([SystemPanelUser].self, forKey: .rows)
        )
    }
}

/// One process under an open app of the table: its id, name and figures.
public struct SystemProcess: Sendable, Codable, Hashable, Identifiable {
    /// The process: its pid, shown from 16×, and when it started.
    public let id: ProcessKey

    /// Its name as the kernel keeps it. Untrusted.
    public let name: Observed<ObservedString>

    /// Its CPU as a share of the whole Mac's.
    public let cpu: Observed<Double>

    /// Its memory footprint in bytes.
    public let memory: Observed<Double>

    /// Its processor power in watts.
    public let power: Observed<Double>

    /// Makes a process.
    public init(
        id: ProcessKey,
        name: Observed<ObservedString>,
        cpu: Observed<Double>,
        memory: Observed<Double>,
        power: Observed<Double>
    ) {
        self.id = id
        self.name = name
        self.cpu = cpu
        self.memory = memory
        self.power = power
    }
}

/// One app or lone process in the table of top users (B16, 4×): its figures, and its largest processes.
public struct SystemTableRow: Sendable, Codable, Hashable, Identifiable {
    /// The most processes shown under an open row; the rest are counted.
    public static let maximumMembers = ProcessList.maximumMembers

    /// What the row is. Only an identity.
    public let id: ProcessList.RowID

    /// The app's folder name, or the process's name. Untrusted.
    public let name: Observed<ObservedString>

    /// How many processes it has. A lone process is one; `nil` when that is not known.
    public let processCount: Int?

    /// Its CPU as a share of the whole Mac's: the figure the table is ranked by.
    public let cpu: Observed<Double>

    /// Its memory footprint in bytes.
    public let memory: Observed<Double>

    /// Its processor power in watts.
    public let power: Observed<Double>

    /// The largest of its processes, at most `maximumMembers`. A lone process has none.
    public let members: [SystemProcess]

    /// How many more processes it has than `members` shows.
    public let moreMembers: Int

    /// Makes a row. Members past `maximumMembers` are counted in `moreMembers`; counts below zero are zero.
    public init(
        id: ProcessList.RowID,
        name: Observed<ObservedString>,
        processCount: Int?,
        cpu: Observed<Double>,
        memory: Observed<Double>,
        power: Observed<Double>,
        members: [SystemProcess],
        moreMembers: Int
    ) {
        self.id = id
        self.name = name
        self.processCount = processCount.map { max($0, 0) }
        self.cpu = cpu
        self.memory = memory
        self.power = power
        self.members = Array(members.prefix(Self.maximumMembers))
        self.moreMembers = max(moreMembers, 0) + max(members.count - Self.maximumMembers, 0)
    }

    /// Whether the row has processes to show.
    public var canOpen: Bool {
        !members.isEmpty || moreMembers > 0
    }

    /// Decodes a row and keeps the initializer's rules.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            id: container.decode(ProcessList.RowID.self, forKey: .id),
            name: container.decode(Observed<ObservedString>.self, forKey: .name),
            processCount: container.decodeIfPresent(Int.self, forKey: .processCount),
            cpu: container.decode(Observed<Double>.self, forKey: .cpu),
            memory: container.decode(Observed<Double>.self, forKey: .memory),
            power: container.decode(Observed<Double>.self, forKey: .power),
            members: container.decode([SystemProcess].self, forKey: .members),
            moreMembers: container.decode(Int.self, forKey: .moreMembers)
        )
    }
}

/// System's table of the apps that use the most right now (B16 at 4× and deeper): the largest by CPU, how many more
/// there are, and whose processes the list covers (decision #33).
public struct SystemTopUsers: Sendable, Codable, Hashable {
    /// The most rows the table shows (B16: the top five).
    public static let maximumRows = 5

    /// The rows in the order they are shown: the largest CPU first, a figure that cannot be right or is not known
    /// last, rows that tie by their shown name and then by id. At most `maximumRows`.
    public let rows: [SystemTableRow]

    /// How many more apps and lone processes there are than the table shows: plain text, not a link, until M2-15.
    public let moreApps: Int

    /// Whose processes the list could measure.
    public let scope: ProcessList.Scope

    /// Processes the system would not let Sight measure. They are counted, never named.
    public let notReadable: Int

    /// Makes a table. The rows are put in order and those past `maximumRows` are counted in `moreApps`; counts below
    /// zero are zero.
    public init(rows: [SystemTableRow], moreApps: Int, scope: ProcessList.Scope, notReadable: Int) {
        let ranked = SystemRanking.ranked(rows, figure: .cpu, value: \.cpu, name: \.name, id: \.id)
        self.rows = Array(ranked.prefix(Self.maximumRows))
        self.moreApps = max(moreApps, 0) + max(rows.count - Self.maximumRows, 0)
        self.scope = scope
        self.notReadable = max(notReadable, 0)
    }

    /// Decodes a table and keeps the initializer's rules.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            rows: container.decode([SystemTableRow].self, forKey: .rows),
            moreApps: container.decode(Int.self, forKey: .moreApps),
            scope: container.decode(ProcessList.Scope.self, forKey: .scope),
            notReadable: container.decode(Int.self, forKey: .notReadable)
        )
    }
}

/// Puts the rows of a list in one fixed order whatever order they come in.
enum SystemRanking {
    /// The rows with the largest figure first, a row whose figure cannot be right or is not known last, and rows that
    /// tie by their shown name, then by id.
    static func ranked<Row>(
        _ rows: [Row],
        figure: SystemFigure,
        value: KeyPath<Row, Observed<Double>>,
        name: KeyPath<Row, Observed<ObservedString>>,
        id: KeyPath<Row, ProcessList.RowID>
    ) -> [Row] {
        rows.sorted { first, second in
            let (one, other) = (rankable(first[keyPath: value], figure), rankable(second[keyPath: value], figure))
            switch (one, other) {
            case let (one?, other?) where one != other: return one > other
            case (.some, nil): return true
            case (nil, .some): return false
            default: break
            }
            let (firstName, secondName) = (shownName(first[keyPath: name]), shownName(second[keyPath: name]))
            return firstName != secondName
                ? firstName < secondName
                : first[keyPath: id].precedes(second[keyPath: id])
        }
    }

    /// A figure's value when it is known and can be right.
    private static func rankable(_ figure: Observed<Double>, _ kind: SystemFigure) -> Double? {
        guard case let .known(reading) = figure else { return nil }
        return kind.value(of: reading)
    }

    /// A name as it is shown: plain text, or "No readable name".
    static func shownName(_ name: Observed<ObservedString>) -> String {
        ProcessList.shownName(name)
    }
}
