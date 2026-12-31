// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The top users of a metric dropdown (A7): the groups with the largest figures, each with its
/// processes, and what the list covers (decision #33).
///
/// The same shape as the per-process sampler's snapshot, which `SightUI` may not import: the app ranks the groups and
/// copies the figures. A list covers only the processes it could read; it says whose they are and how many could not
/// be read, and a process whose figure is unknown is counted, never shown as zero.
public struct ProcessList: Sendable, Codable, Hashable {
    /// The most rows a list shows (VIT-1, VIT-2: the top five).
    public static let maximumRows = 5

    /// The most processes shown under an open row; the rest are counted.
    public static let maximumMembers = 4

    /// What the figures are.
    public enum Measure: String, Sendable, Codable, Hashable, CaseIterable {
        /// CPU time as a share of the whole Mac's, from 0 to 1: the app divides cores by the core count.
        case cpu
        /// Physical memory footprint, in bytes.
        case memory
        /// A process's bytes read plus bytes written, per second, as exact rates (M1-12, second part).
        case disk
        /// A process's CPU energy, in watts (M1-12, second part). Never "Energy impact" (decision #58).
        case power

        /// What a figure is, which sets its unit, how it is written and which values cannot be right.
        var figure: SystemFigure {
            switch self {
            case .cpu: .cpu
            case .memory: .memory
            case .disk: .diskRate
            case .power: .power
            }
        }

        /// The unit a row's bar compares in, or `nil` for a list whose rows draw no bar: a process's disk counters
        /// are not what the Mac's disk activity counts, and there is no machine total for energy, so neither has a
        /// whole for a row to be a share of.
        var unit: VitalUnit? {
            switch self {
            case .cpu: .fraction
            case .memory: .memoryBytes
            case .disk, .power: nil
            }
        }

        /// Whether a row draws a bar, and reads the share it stands for: CPU and memory only.
        var drawsBar: Bool {
            unit != nil
        }

        /// A figure as written and read, or what stands in its place: "—" for one that cannot be right in its unit,
        /// "No reading" before a process's first rate. Unknown is never zero. Rates are exact, never the compact form.
        func readout(_ figure: Observed<Double>, formatter: SightFormatter) -> VitalReadout {
            self.figure.readout(figure, formatter: formatter)
        }
    }

    /// Whose processes the list could measure.
    public enum Scope: String, Sendable, Codable, Hashable, CaseIterable {
        /// The person's own processes: without the helper, other accounts' cannot be read.
        case yourProcesses
        /// Every process on the Mac, once the helper (M4) can read them.
        case allProcesses
    }

    /// What a row is, independently of its displayed name.
    public enum RowID: Sendable, Codable, Hashable {
        /// The processes grouped under macOS.
        case macOS
        /// The processes of the app bundle at this path. Untrusted text, used only as an identity and to keep a
        /// fixed order; never opened, matched or logged.
        case app(ObservedString)
        /// One process that is not inside any app bundle.
        case process(ProcessKey)

        /// Apps and macOS use the same glyph and can show their member processes.
        public var isGroup: Bool {
            switch self {
            case .app, .macOS: true
            case .process: false
            }
        }

        /// A fixed order for ties on figure and name. First macOS, then apps by path and processes by pid and start.
        func precedes(_ other: Self) -> Bool {
            switch (self, other) {
            case (_, .macOS):
                false
            case (.macOS, _):
                true
            case let (.app(first), .app(second)):
                (first.untrusted, first.isTruncated ? 1 : 0) < (second.untrusted, second.isTruncated ? 1 : 0)
            case (.app, .process):
                true
            case (.process, .app):
                false
            case let (.process(first), .process(second)):
                (first.pid, first.startMicroseconds) < (second.pid, second.startMicroseconds)
            }
        }
    }

    /// One process under an open row.
    public struct Member: Sendable, Codable, Hashable, Identifiable {
        /// The process.
        public let id: ProcessKey
        /// Its name as the kernel keeps it. Untrusted.
        public let name: Observed<ObservedString>
        /// Its figure, unknown on its first pass for a rate.
        public let figure: Observed<Double>

        /// Makes a member.
        public init(id: ProcessKey, name: Observed<ObservedString>, figure: Observed<Double>) {
            self.id = id
            self.name = name
            self.figure = figure
        }
    }

    /// An app, macOS or a lone process, with its figure and its largest processes.
    public struct Row: Sendable, Codable, Hashable, Identifiable {
        /// What the row is.
        public let id: RowID
        /// The group title, including names read from the system. Untrusted.
        public let name: Observed<ObservedString>
        /// The figure the list is ranked by. A ranked row always has one; it may still be a value that cannot be
        /// right, which shows as "—".
        public let figure: Double
        /// The largest of its processes, at most `maximumMembers`. A lone process has none.
        public let members: [Member]
        /// How many more processes it has than `members` shows.
        public let moreMembers: Int

        /// Makes a row. Members past `maximumMembers` are counted in `moreMembers`.
        public init(id: RowID, name: Observed<ObservedString>, figure: Double, members: [Member], moreMembers: Int) {
            self.id = id
            self.name = name
            self.figure = figure
            self.members = Array(members.prefix(ProcessList.maximumMembers))
            self.moreMembers = max(moreMembers, 0) + max(members.count - ProcessList.maximumMembers, 0)
        }

        /// Whether the row has processes to show.
        public var canOpen: Bool {
            !members.isEmpty || moreMembers > 0
        }
    }

    /// What the figures are.
    public let measure: Measure
    /// The rows in the order they are shown, at most `maximumRows` (`ranked(_:by:)`).
    public let rows: [Row]
    /// Whose processes the list could measure.
    public let scope: Scope
    /// Processes the system would not let Sight measure. They are counted, never named.
    public let notReadable: Int
    /// Groups with no figure yet have no place in the order.
    public let unranked: Int
    /// For CPU only: the share of the whole Mac's CPU that no listed process accounts for. Unknown on the first pass
    /// and after a hole. Its owner is not named, since it holds the person's own short-lived processes too. Always
    /// `nil` for every other measure, which have no such figure (decision #33 c).
    public let notInList: Observed<Double>?

    /// Makes a list. The rows are put in order (`ranked(_:by:)`) and those past `maximumRows` are dropped; counts
    /// below zero are zero; a "Not in this list" figure is kept for CPU only.
    public init(
        measure: Measure,
        rows: [Row],
        scope: Scope,
        notReadable: Int,
        unranked: Int,
        notInList: Observed<Double>?
    ) {
        self.measure = measure
        self.rows = Array(Self.ranked(rows, by: measure).prefix(Self.maximumRows))
        self.scope = scope
        self.notReadable = max(notReadable, 0)
        self.unranked = max(unranked, 0)
        self.notInList = measure == .cpu ? notInList : nil
    }

    /// The rows in the order a list shows them: the largest figure first, a row whose figure cannot be right in its
    /// unit last, and rows that tie by their shown name and then by id, so the same rows always come in the same
    /// order whatever order they were given in.
    static func ranked(_ rows: [Row], by measure: Measure) -> [Row] {
        rows.sorted { first, second in
            let (one, other) = (measure.figure.value(of: first.figure), measure.figure.value(of: second.figure))
            switch (one, other) {
            case let (one?, other?) where one != other: return one > other
            case (.some, nil): return true
            case (nil, .some): return false
            default: break
            }
            let (name, otherName) = (shownName(first.name), shownName(second.name))
            return name != otherName ? name < otherName : first.id.precedes(second.id)
        }
    }

    /// A name read from the system, as it is shown: plain text, or "No readable name".
    static func shownName(_ name: Observed<ObservedString>) -> String {
        switch name {
        case let .known(text): ObservedText.shown(text)
        case .unknown: ObservedText.unreadable
        }
    }

    /// Decodes a list and keeps the initializer's rules.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            measure: container.decode(Measure.self, forKey: .measure),
            rows: container.decode([Row].self, forKey: .rows),
            scope: container.decode(Scope.self, forKey: .scope),
            notReadable: container.decode(Int.self, forKey: .notReadable),
            unranked: container.decode(Int.self, forKey: .unranked),
            notInList: container.decodeIfPresent(Observed<Double>.self, forKey: .notInList)
        )
    }
}

public extension ProcessList.Row {
    /// Decodes a row and keeps the initializer's rules.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            id: container.decode(ProcessList.RowID.self, forKey: .id),
            name: container.decode(Observed<ObservedString>.self, forKey: .name),
            figure: container.decode(Double.self, forKey: .figure),
            members: container.decode([ProcessList.Member].self, forKey: .members),
            moreMembers: container.decode(Int.self, forKey: .moreMembers)
        )
    }
}
