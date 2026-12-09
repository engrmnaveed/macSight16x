// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A process table held in memory: the records one provider reported at one moment.
public struct ProcessSnapshot: ProcessTable, Sendable, Equatable {
    private var byKey: [ProcessKey: ObservedProcess]

    /// Makes a table from records. Where two records share a key, the later one wins.
    public init(_ processes: some Sequence<ObservedProcess>) {
        var byKey: [ProcessKey: ObservedProcess] = [:]
        for process in processes {
            byKey[process.key] = process
        }
        self.byKey = byKey
    }

    /// The record for this process, or `nil` if the table has none.
    public func process(_ key: ProcessKey) -> ObservedProcess? {
        byKey[key]
    }

    /// How many processes the table holds.
    public var count: Int {
        byKey.count
    }

    /// Every record, in order of pid and then start time.
    public var processes: [ObservedProcess] {
        byKey.values.sorted { ($0.key.pid, $0.key.startMicroseconds) < ($1.key.pid, $1.key.startMicroseconds) }
    }
}

extension ProcessSnapshot: Codable {
    private enum CodingKeys: String, CodingKey {
        case processes
    }

    /// Decodes the records. Where two share a key, the later one wins.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(container.decode([ObservedProcess].self, forKey: .processes))
    }

    /// Encodes the records in order of pid and then start time, so equal tables code the same.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(processes, forKey: .processes)
    }
}
