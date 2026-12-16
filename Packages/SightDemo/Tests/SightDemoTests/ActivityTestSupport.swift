// SPDX-License-Identifier: Apache-2.0

import CryptoKit
import Foundation
import SightActorsCore
import SightCore
@testable import SightDemo
import SightExplain
import SightNet
import Testing

/// The data files the app bundles, read from this checkout. Demo mode reads none of them itself: the caller passes
/// them in, as these tests do.
enum Bundled {
    static let root = CopyGuide.url
        .deletingLastPathComponent() // design
        .deletingLastPathComponent() // docs
        .deletingLastPathComponent() // the repository

    /// A file's bytes, or none if it is not in this checkout.
    static func bytes(_ path: String) -> [UInt8] {
        guard let data = try? Data(contentsOf: root.appending(path: path)) else { return [] }
        return [UInt8](data)
    }

    /// The bundled public suffix list, with the digest of its bytes worked out here, as the app will.
    static let suffixes: PublicSuffixList = {
        let list = Bundled.bytes("Resources/Registry/public_suffix_list.dat")
        return PublicSuffixList(bundled: list, sha256: Array(SHA256.hash(data: list)))
    }()

    /// The bundled agent registry, or `nil` if it was refused.
    static let registry: AgentRegistry? = try? AgentRegistry(decoding: bytes("Resources/Registry/agents.json"))
}

/// The sample day's activity as the tests read it.
enum Activity {
    /// The activity with the bundled suffix list and registry.
    static func make(
        suffixes: PublicSuffixList = Bundled.suffixes,
        registry: AgentRegistry? = Bundled.registry,
        scenario: DemoScenario = Day.scenario
    ) throws -> DemoActivity {
        try DemoActivity(scenario: scenario, suffixes: suffixes, registry: registry)
    }

    /// The words of the sample day, as the copy guide's examples write them: 24-hour, on the sample day's clock.
    static let context = SentenceContext(
        reserved: Bundled.registry.map(ReservedNames.init(registry:)) ?? .withoutRegistry,
        suffixes: Bundled.suffixes,
        formatter: Day.formatter
    )

    /// The connections among inputs, in their order.
    static func records(_ inputs: [BurstGrouper.Input]) -> [ConnectionActivity] {
        inputs.compactMap { input in
            if case let .connection(record) = input {
                return record
            }
            return nil
        }
    }

    /// The gaps among inputs, in their order.
    static func gaps(_ inputs: [BurstGrouper.Input]) -> [StreamGap] {
        inputs.compactMap { input in
            if case let .gap(gap) = input {
                return gap
            }
            return nil
        }
    }

    /// The watermarks among inputs, in their order.
    static func watermarks(_ inputs: [BurstGrouper.Input]) -> [Watermark] {
        inputs.compactMap { input in
            if case let .watermark(watermark) = input {
                return watermark
            }
            return nil
        }
    }

    /// The latest moment a record reports: its end, or its last sighting.
    static func moment(_ record: ConnectionActivity) -> Date {
        max(record.end?.time ?? record.lastSeen, record.lastSeen)
    }

    /// Each change of the sample day's connection stream, paired with the input made of it, in the stream's order.
    static func pairs(_ activity: DemoActivity) throws -> [(
        change: Timed<ConnectionEvent>,
        record: ConnectionActivity
    )] {
        let changes = Day.scenario.connectionChanges
        let records = records(activity.inputs(through: Day.now))
        try #require(changes.count == records.count, "\(records.count) inputs for \(changes.count) changes")
        return Array(zip(changes, records))
    }

    /// The process that made a change's connection.
    static func process(of change: Timed<ConnectionEvent>) throws -> ObservedProcess {
        let record = try #require(change.event.record)
        guard case let .known(key) = record.process else {
            throw ActivityTestFailure.noProcess
        }
        return try #require(Day.scenario.processes.first { $0.key == key })
    }

    /// The actor behind a change's connection.
    static func actor(of change: Timed<ConnectionEvent>) throws -> DemoActor {
        try #require(Day.scenario.actor(of: process(of: change).key))
    }
}

/// Why a helper above could not give what a test asked of it.
enum ActivityTestFailure: Error {
    case noProcess
}
