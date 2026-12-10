// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The top users of a metric dropdown (A7): the apps and lone processes with the largest figures, each with its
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

        /// The unit a figure is written in.
        var unit: VitalUnit {
            switch self {
            case .cpu: .fraction
            case .memory: .memoryBytes
            }
        }
    }

    /// Whose processes the list could measure.
    public enum Scope: String, Sendable, Codable, Hashable, CaseIterable {
        /// The person's own processes: without the helper, other accounts' cannot be read.
        case yourProcesses
        /// Every process on the Mac, once the helper (M4) can read them.
        case allProcesses
    }

    /// What a row is: an app bundle, by its path, or one process outside any bundle.
    public enum RowID: Sendable, Codable, Hashable {
        /// The processes of the app bundle at this path. Untrusted text, used only as an identity.
        case app(ObservedString)
        /// One process that is not inside any app bundle.
        case process(ProcessKey)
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

    /// One app or lone process, with its figure and its largest processes.
    public struct Row: Sendable, Codable, Hashable, Identifiable {
        /// What the row is.
        public let id: RowID
        /// The app's folder name, or the process's name. Untrusted.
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
    /// The rows, largest first, at most `maximumRows`.
    public let rows: [Row]
    /// Whose processes the list could measure.
    public let scope: Scope
    /// Processes the system would not let Sight measure. They are counted, never named.
    public let notReadable: Int
    /// Apps and lone processes with no figure yet: they have no place in the order, and are not shown as zero.
    public let unranked: Int
    /// For CPU only: the share of the whole Mac's CPU that no listed process accounts for. Unknown on the first pass
    /// and after a hole. Its owner is not named, since it holds the person's own short-lived processes too.
    public let notInList: Observed<Double>?

    /// Makes a list. Rows past `maximumRows` are dropped; counts below zero are zero.
    public init(
        measure: Measure,
        rows: [Row],
        scope: Scope,
        notReadable: Int,
        unranked: Int,
        notInList: Observed<Double>?
    ) {
        self.measure = measure
        self.rows = Array(rows.prefix(Self.maximumRows))
        self.scope = scope
        self.notReadable = max(notReadable, 0)
        self.unranked = max(unranked, 0)
        self.notInList = notInList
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
