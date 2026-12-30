// SPDX-License-Identifier: Apache-2.0

import CryptoKit
import Foundation
import SightActorsCore
import SightActorsSessions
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

    /// A file's bytes. One that is not there fails the test that asks for it.
    static func bytes(_ path: String) -> [UInt8] {
        do {
            return try [UInt8](Data(contentsOf: root.appending(path: path)))
        } catch {
            Issue.record(error, "\(path) could not be read")
            return []
        }
    }

    /// The bundled public suffix list, with the digest of its bytes worked out here, as the app will.
    static let suffixes: PublicSuffixList = {
        let list = Bundled.bytes("Resources/Registry/public_suffix_list.dat")
        return PublicSuffixList(bundled: list, sha256: Array(SHA256.hash(data: list)))
    }()

    /// The bundled agent registry, or `nil` if it was refused.
    static let registry: AgentRegistry? = try? AgentRegistry(decoding: bytes("Resources/Registry/agents.json"))
}

extension ActorsToday {
    /// What a reading of the list adds up to at a moment.
    init(_ reading: AgentsReading, at moment: Date) {
        self.init(reading.ledger, connections: reading.connections, at: moment)
    }

    /// Inputs of the sample day added up, as a source that can know everything of a connection told of them.
    init(toldOf inputs: [BurstGrouper.Input], at moment: Date) {
        self.init(
            inputs, dayStart: Day.scenario.dayStart,
            connections: .seen(ProviderCapabilities.demo.coverage, areDecided: true), at: moment
        )
    }
}

/// The sample day's activity as the tests read it.
enum Activity {
    /// The activity with the bundled suffix list and registry.
    static func make(
        suffixes: PublicSuffixList = Bundled.suffixes,
        registry: AgentRegistry? = Bundled.registry,
        scenario: DemoScenario = Day.scenario,
        answers: [ActorID: PersonsAnswer] = [:],
        observer: DemoObserver = .everything
    ) throws -> DemoActivity {
        try DemoActivity(
            scenario: scenario, suffixes: suffixes, registry: registry, answers: answers, observer: observer
        )
    }

    /// The subject of the session that started from the process that plays a part, as the day's connections name it: an
    /// agent's name and identifier are those of each of its sessions.
    static func subject(startedAs part: SampleProcess) throws -> Subject {
        let attribution = try make().attribution
        return try attribution.subject(of: #require(attribution.facts(startedAs: part)).actor, at: Day.now)
    }

    /// The words of the sample day, as the copy guide's examples write them: 24-hour, on the sample day's clock.
    static let context = SentenceContext(
        reserved: Bundled.registry.map(ReservedNames.init(registry:)) ?? .withoutRegistry,
        suffixes: Bundled.suffixes,
        formatter: Day.formatter
    )

    /// Every connection among inputs, in their order: the scenario's and another account's program's.
    static func everyRecord(_ inputs: [BurstGrouper.Input]) -> [ConnectionActivity] {
        inputs.compactMap { input in
            if case let .connection(record) = input {
                return record
            }
            return nil
        }
    }

    /// The scenario's connections among inputs, in their order: those the person's own account made, one for each
    /// change of the scenario's connection stream. Another account's program's connection is the day's own fixture
    /// (`otherAccountRecords(_:)`).
    static func records(_ inputs: [BurstGrouper.Input]) -> [ConnectionActivity] {
        everyRecord(inputs).filter { $0.subject.account == .person }
    }

    /// The connections of another account's program among inputs, in their order.
    static func otherAccountRecords(_ inputs: [BurstGrouper.Input]) -> [ConnectionActivity] {
        everyRecord(inputs).filter { $0.subject.account == .another }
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

    /// The stretches seen only at looks among inputs, in their order.
    static func looks(_ inputs: [BurstGrouper.Input]) -> [LookedOnly] {
        inputs.compactMap { input in
            if case let .lookedOnly(stretch) = input {
                return stretch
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
