// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

// What the inspector's tests build from: a process table made by hand, and an inspection of one connection with the
// facts a test changes one at a time. Names, teams and identifiers are made up (com.example.*, EXAMPLETM1), but for the
// copy guide's sample names; hosts are under .example and addresses from the documentation ranges.

/// Process records and tables, made by hand.
enum Processes {
    /// The account the sample person's processes run as.
    static let person: UInt32 = 501

    /// A process's key: a pid, and the second it started.
    static func key(_ pid: Int32, at start: Int64) -> ProcessKey {
        ProcessKey(pid: pid, startMicroseconds: start * 1_000_000)
    }

    static func record(
        _ key: ProcessKey,
        parent: Observed<ProcessKey> = .unknown(.notReported),
        name: String? = nil,
        path: String? = nil,
        signing: Observed<SigningIdentity> = .unknown(.notReported),
        account: Observed<UInt32> = .known(person)
    ) -> ObservedProcess {
        ObservedProcess(
            key: key,
            source: .demo,
            parent: parent,
            ownerUserID: account,
            executablePath: path.map { .known(ObservedString($0)) } ?? .unknown(.notReported),
            name: name.map { .known(ObservedString($0)) } ?? .unknown(.notReported),
            signing: signing,
            workingDirectory: .unknown(.notReported),
            responsible: .unknown(.notReported),
            firstSeen: key.startDate,
            lastSeen: key.startDate,
            exit: nil
        )
    }

    /// A table of records. `anyOrder` answers that every process started before every other, as a broken table might,
    /// so that only the walk's own rules can end it.
    final class Table: ProcessTable {
        private let records: [ProcessKey: ObservedProcess]
        private let anyOrder: Bool
        /// How many records were asked for.
        private(set) var reads = 0

        init(_ records: [ObservedProcess], anyOrder: Bool = false) {
            self.records = Dictionary(records.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
            self.anyOrder = anyOrder
        }

        func process(_ key: ProcessKey) -> ObservedProcess? {
            reads += 1
            return records[key]
        }

        func started(_ earlier: ProcessKey, before later: ProcessKey) -> Bool {
            anyOrder || earlier.startMicroseconds < later.startMicroseconds
        }
    }

    /// `launchd`'s key, which starts everything.
    static let launchd = key(1, at: 0)

    /// The chain of B10's frame without its shell and its `node`, which the copy guide's sample day has not: curl,
    /// which Claude Code ran, which Terminal started.
    static let curl = key(48213, at: 300)
    static let claudeCode = key(47102, at: 200)
    static let terminal = key(611, at: 100)

    static func sample(
        curlPath: String? = "/usr/bin/curl",
        signing: Observed<SigningIdentity> = .unknown(.notReported),
        terminalParent: Observed<ProcessKey> = .known(launchd)
    ) -> [ObservedProcess] {
        [
            record(curl, parent: .known(claudeCode), name: "curl", path: curlPath, signing: signing),
            record(claudeCode, parent: .known(terminal), name: "Claude Code"),
            record(terminal, parent: terminalParent, name: "Terminal"),
        ]
    }

    static func chain(of key: ProcessKey = curl, in records: [ObservedProcess] = sample()) throws -> ProcessChain {
        try #require(ProcessChain(of: key, in: Table(records)), "no chain")
    }

    /// A process alone, with nothing known above it.
    static func alone(
        name: String? = "curl",
        path: String? = nil,
        signing: Observed<SigningIdentity> = .unknown(.notReported)
    ) throws -> ProcessChain {
        try chain(in: [record(curl, name: name, path: path, signing: signing)])
    }
}

/// Inspections of one connection, with the parts a test does not give made to agree with it.
enum Inspections {
    /// The words' context: the names of the bundled registry are reserved, as they are in the app.
    static func context(_ formatter: SightFormatter = Formats24.formatter) throws -> SentenceContext {
        let registry = try #require(BundledRegistry.registry, "the bundled registry was refused")
        return SentenceContext(
            reserved: ReservedNames(registry: registry),
            suffixes: Suffixes.bundled,
            formatter: formatter
        )
    }

    /// B10's connection, which Sight held at 09:40:07 and the person kept stopped at 09:40:31.
    static func keptStopped() throws -> ConnectionActivity {
        try ConnectionActivityTests.activity(
            subject: Subjects.registered("Claude Code"),
            tool: .named(ObservedString("curl")),
            destination: Places.host("files.drop.example"),
            bytes: .known(ByteCounts(sent: 0, received: 0)),
            firstSeen: heldFrom,
            lastSeen: heldUntil,
            end: ConnectionEnd(time: heldUntil, isExact: true),
            firstContact: ConnectionActivity.FirstContact(forActor: .known(true), forMac: .known(true)),
            verdict: .stop,
            reason: .scored,
            hold: HoldFacts(id: HoldID(), attempted: .known(1_200_000), outcome: .keptStoppedByYou),
            remote: .known(Endpoint(address: .ipv4(203, 0, 113, 77), port: 443))
        )
    }

    static let heldFrom = SampleTime.at(9, 40, 7)
    static let heldUntil = SampleTime.at(9, 40, 31)

    static func make(
        _ connection: ConnectionActivity,
        isBrowsers: Observed<Bool> = .known(false),
        local: Observed<Endpoint> = .unknown(.notReported),
        processes: Observed<ProcessChain> = .unknown(.notReported),
        actorProcess: ProcessKey? = nil,
        session: Observed<SessionStart>? = nil,
        owner: ServiceOwner? = nil,
        firstSightings: ConnectionInspection.FirstSightings = .init(
            forActor: .unknown(.notReported),
            forMac: .unknown(.notReported)
        ),
        hold: ConnectionInspection.HoldSpan? = nil
    ) throws(InspectionRefusal) -> ConnectionInspection {
        try ConnectionInspection(
            connection: connection,
            isBrowsers: isBrowsers,
            local: local,
            transport: .known(.tcp),
            processes: processes,
            actorProcess: actorProcess,
            session: session ?? (connection.subject.session == nil ? nil : .unknown(.notReported)),
            owner: owner,
            firstSightings: firstSightings,
            hold: hold
        )
    }

    /// What the inspector says of a connection with nothing more known of it.
    static func content(
        _ connection: ConnectionActivity,
        processes: Observed<ProcessChain> = .unknown(.notReported),
        now: Date = SampleTime.now
    ) throws -> InspectorContent {
        try content(make(connection, processes: processes), now: now)
    }

    /// What the inspector says, with no gap in observing but those a test gives.
    static func content(
        _ inspection: ConnectionInspection,
        gaps: [StreamGap] = [],
        now: Date = SampleTime.now,
        context: SentenceContext? = nil
    ) throws -> InspectorContent {
        try #require(InspectorContent(
            inspection,
            gaps: gaps,
            at: SampleTime.watermark(now),
            context: context ?? Self.context()
        ))
    }

    /// A connection to a destination, open and with nothing decided on it, by an app.
    static func connection(
        _ destination: Destination,
        subject: Subject? = nil,
        bytes: Observed<ByteCounts> = .known(ByteCounts(sent: 1000, received: 2000)),
        firstContact: ConnectionActivity.FirstContact? = nil,
        hold: HoldFacts? = nil,
        ended: Bool = true,
        remote: Observed<Endpoint>? = nil
    ) throws -> ConnectionActivity {
        try ConnectionActivityTests.activity(
            subject: subject ?? Subjects.observed("Example App"),
            destination: destination,
            bytes: bytes,
            firstSeen: heldFrom,
            lastSeen: ended ? heldUntil : heldFrom,
            end: ended ? ConnectionEnd(time: heldUntil, isExact: true) : nil,
            firstContact: firstContact,
            verdict: hold.map { $0.outcome == .waiting ? .hold : $0.outcome.isStopped ? .stop : .pass },
            hold: hold,
            remote: remote
        )
    }

    /// A connection whose destination is not kept, as a browser's own is recorded.
    static func notKept(
        subject: Subject? = nil,
        bytes: Observed<ByteCounts> = .known(ByteCounts(sent: 1000, received: 2000)),
        hold: HoldFacts? = nil
    ) throws -> ConnectionActivity {
        try connection(
            .notKept,
            subject: subject,
            bytes: bytes,
            firstContact: DestinationNotKeptTests.contact(.unknown(.notReported), .unknown(.notReported)),
            hold: hold
        )
    }
}

extension HoldFacts.Outcome {
    /// Whether the hold ended with the connection stopped.
    var isStopped: Bool {
        self == .keptStoppedByYou || self == .stoppedAtTimeout
    }
}

extension InspectorContent {
    /// A field by its identity, or a failed test.
    func field(_ id: InspectorField.ID) throws -> InspectorField {
        try #require(all.first { $0.id == id }, "no field \(id)")
    }

    /// Every field, in the frame's order.
    var all: [InspectorField] {
        InspectorFields.Section.allCases.flatMap { fields[$0] }
    }

    /// A field's lines, with the note under each after " / ", in a reading.
    func lines(_ id: InspectorField.ID, _ kind: SentenceReading.Kind = .styled) throws -> [String] {
        try field(id).lines.map { line in
            [line.text, line.note].compactMap { $0?.reading(kind).text }.joined(separator: " / ")
        }
    }

    /// Everything the inspector would draw or read aloud, in both readings, for a test that something is nowhere in
    /// it.
    var everything: String {
        let sentences = [summary] + path.nodes.flatMap { [$0.title, $0.caption].compactMap(\.self) }
            + all.flatMap { field in field.lines.flatMap { [$0.text, $0.note].compactMap(\.self) } }
        return sentences.flatMap { [$0.reading(.plain).text, $0.reading(.styled).text] }.joined(separator: "\n")
    }
}
