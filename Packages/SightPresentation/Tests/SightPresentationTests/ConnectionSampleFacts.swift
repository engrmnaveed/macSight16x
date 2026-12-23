// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightDemo
@testable import SightExplain
import SightNet
import SightPolicy
@testable import SightUI
import Testing

/// The connections the inspector's samples stand for (`ConnectionSamples.states`), as facts: what a source would report
/// for each, made into an inspection as the app makes one. The hold is the sample day's own; the other states, which
/// the day does not have, are made by hand. Names, teams and identifiers are made up (com.example.*, EXAMPLETM1), hosts
/// and addresses are the copy guide's or from the documentation ranges.
enum ConnectionSampleFacts {
    static let scenario = ActivityDemoTests.scenario

    /// What the samples are worded in: US English on the sample day's clock, as every reference image is.
    static let context = SentenceContext(
        reserved: ActivityDemoTests.registry.map(ReservedNames.init(registry:)) ?? .withoutRegistry,
        suffixes: ActivityDemoTests.suffixes,
        formatter: SightFormatter(
            locale: Locale(identifier: "en_US"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: .gmt
        )
    )

    /// A clock time on the sample day, `days` before it.
    static func at(_ hour: Int, _ minute: Int, _ second: Double = 0, daysBefore days: Int = 0) -> Date {
        let minutes = (hour - days * 24) * 60 + minute
        return scenario.dayStart.addingTimeInterval(Double(minutes * 60) + second)
    }

    // MARK: The sample day's hold

    /// The hold as it stands at a moment of the sample day, at whole seconds.
    @MainActor
    static func hold(at moment: Date) throws -> InspectorContent {
        let activity = try ActivityDemoTests.activity()
        let inspections = DemoInspections(scenario: scenario, activity: activity)
        var held: ConnectionID?
        for case let .connection(record) in activity.inputs(through: moment) where record.hold != nil {
            held = record.id
        }
        let id = try #require(held, "the day has no hold at \(moment)")
        let inspection = try #require(try inspections.inspect(id, through: moment))
        return try content(inspection, gaps: inspections.gaps(through: moment), now: moment)
    }

    // MARK: The states made by hand

    /// A download from a service the knowledge base has, with every fact known.
    static func known() throws -> InspectorContent {
        let claudeCode = try agent()
        let tool = Key(47988, at: 40)
        var facts = try Facts(
            claudeCode, destination: service("github", "GitHub", host: "github.com", "code-hosting")
        )
        facts.tool = .named(ObservedString("git-remote-https"))
        facts.remote = Endpoint(address: .ipv4(192, 0, 2, 4), port: 443)
        facts.bytes = ByteCounts(sent: 310_000, received: 4_200_000)
        facts.verdict = .pass
        facts.reason = .inScope
        return try content(ConnectionInspection(
            connection: facts.connection(),
            isBrowsers: .known(false),
            local: .unknown(.notReported),
            transport: .known(.tcp),
            processes: .known(chain(of: tool, in: [
                record(
                    tool, parent: Key(47980, at: 30), name: "git-remote-https",
                    path: "/usr/libexec/git-core/git-remote-https",
                    signing: signing("com.example.git-remote-https", isPlatform: true, .anchoredToApple)
                ),
                record(Key(47980, at: 30), parent: Key(47102, at: 20), name: "zsh"),
                record(Key(47102, at: 20), parent: Key(611, at: 10), name: "Claude Code"),
                record(Key(611, at: 10), parent: .launchd, name: "Terminal"),
            ])),
            actorProcess: Key(47102, at: 20).key,
            session: .known(SessionStart(
                subject: claudeCode, project: .known(ObservedString("acme-api")), start: at(9, 12)
            )),
            owner: ServiceOwner(validated: ObservedString("GitHub"), of: ServiceKey("github")),
            firstSightings: .init(
                forActor: .known(at(11, 2, 40, daysBefore: 1)), forMac: .known(at(8, 15, 9, daysBefore: 4))
            ),
            hold: nil
        ))
    }

    /// A connection of which Sight has nothing but that it was there, in a hold that ended with no answer known. The
    /// knowledge base recognized its service, and gave neither a host nor a category.
    static func notKnown() throws -> InspectorContent {
        let subject = try Subject(
            id: ActorID(), session: nil, kind: .notKnown, name: .unnamed,
            basis: Subject.Basis(strength: .none, rule: nil, sessionRootRunning: nil)
        )
        var facts = try Facts(subject, destination: Destination(
            naming: .service(
                ServiceKey("github"), name: ServiceName(validated: ObservedString("GitHub")),
                host: .unknown(.notReported)
            ),
            claim: nil, category: nil, ownerKnown: false
        ))
        facts.tool = .notKnown(.notReported)
        facts.firstContact = try .init(forActor: .unknown(.notReported), forMac: .unknown(.notReported))
        facts.verdict = .hold
        facts.hold = HoldFacts(id: HoldID(), attempted: .unknown(.notReported), outcome: .waiting)
        return try content(facts.inspection(
            hold: ConnectionInspection.HoldSpan(start: .unknown(.notReported), end: nil)
        ))
    }

    /// A bot's connection to an address with no name, through a program whose signature nobody checked, across a gap in
    /// observing.
    static func nameHidden() throws -> InspectorContent {
        let bot = try Subject(
            id: ActorID(), session: SessionID(), kind: .bot, name: .observed(ObservedString("OpenClaw")),
            basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: .known(true))
        )
        let address = InternetAddress.ipv4(198, 51, 100, 23)
        var facts = try Facts(bot, destination: Destination(
            naming: .address(address, nameUnknown: .notReported), claim: nil, category: nil, ownerKnown: false
        ))
        facts.tool = .named(ObservedString("node"))
        facts.remote = Endpoint(address: address, port: 443)
        facts.bytes = ByteCounts(sent: 12000, received: 3400)
        facts.firstSeen = at(9, 41)
        facts.lastSeen = at(9, 43)
        facts.firstContact = try .init(forActor: .known(true), forMac: .known(true))
        facts.verdict = .note
        facts.reason = .scored
        let node = Key(2210, at: 10)
        let inspection = try facts.inspection(processes: chain(of: node, in: [record(
            node, parent: .launchd, name: "node",
            signing: signing("com.example.node", team: "EXAMPLETM1", .notChecked)
        )]))
        return try content(inspection, gaps: [gap(from: at(9, 42), to: at(9, 42, 5))])
    }

    /// Another account's connection to an address, with no filter to decide on it.
    static func anotherAccount() throws -> InspectorContent {
        let subject = try Subject(
            id: ActorID(), session: nil, kind: .program, name: .observed(ObservedString("sync-helper")),
            basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: nil), account: .another
        )
        let address = InternetAddress.ipv6(high: 0x2001_0DB8_85A3_0000, low: 0x0000_8A2E_0370_7334)
        var facts = try Facts(subject, destination: Destination(
            naming: .address(address, nameUnknown: .notReported), claim: nil, category: nil, ownerKnown: false
        ))
        facts.remote = Endpoint(address: address, port: 443)
        facts.bytes = ByteCounts(sent: 4100, received: 88000)
        return try content(facts.inspection())
    }

    /// A connection to a program on this Mac that the person allowed.
    static func thisMac() throws -> InspectorContent {
        let claudeCode = try agent()
        var facts = try Facts(claudeCode, destination: Destination(
            naming: .thisMac(name: ServiceName(validated: ObservedString("PostgreSQL")), port: .known(5432)),
            claim: nil, category: nil, ownerKnown: false
        ))
        facts.tool = .named(ObservedString("node"))
        facts.remote = Endpoint(address: .ipv4(127, 0, 0, 1), port: 5432)
        facts.bytes = ByteCounts(sent: 61000, received: 47000)
        facts.verdict = .pass
        facts.reason = .rule
        let node = Key(48001, at: 30)
        return try content(facts.inspection(
            processes: chain(of: node, in: [record(node, parent: nil, name: "node")]),
            session: SessionStart(subject: claudeCode, project: .known(ObservedString("acme-api")), start: at(9, 12))
        ))
    }

    /// A hold that stopped by itself, with every name as long as it comes, a chain longer than the walk follows, and a
    /// gap in observing inside it.
    static func long() throws -> InspectorContent {
        let claudeCode = try agent()
        let key = "example-packages"
        var facts = try Facts(claudeCode, destination: service(
            key, ConnectionSamples.longService, host: ConnectionSamples.longHost, "package-registries"
        ))
        facts.tool = .named(ObservedString(ConnectionSamples.longProgram))
        facts.remote = Endpoint(
            address: .ipv6(high: 0x2001_0DB8_85A3_4D5E, low: 0x1319_8A2E_9370_7334), port: 65535
        )
        facts.bytes = ByteCounts(sent: 999, received: 0)
        facts.firstSeen = at(9, 41)
        facts.lastSeen = at(9, 41, 0.75)
        facts.verdict = .stop
        facts.reason = .scored
        facts.hold = HoldFacts(id: HoldID(), attempted: .known(1_200_000), outcome: .stoppedAtTimeout)
        let program = Key(4_194_303, at: 1000)
        let above = (1 ... 300).map { Key(48000 - Int32($0), at: 1000 - Int64($0)) }
        let records = above.enumerated().map { place, key in
            record(
                key, parent: place + 1 < above.count ? above[place + 1] : .launchd,
                name: "\(ConnectionSamples.longParent)\(place + 1)"
            )
        }
        let sighting = at(10, 40, 7, daysBefore: 1)
        let inspection = try ConnectionInspection(
            connection: facts.connection(),
            isBrowsers: .known(false),
            local: .unknown(.notReported),
            transport: .known(.tcp),
            processes: .known(chain(of: program, in: [record(
                program, parent: above[0], name: ConnectionSamples.longProgram, path: ConnectionSamples.longPath,
                signing: signing(
                    "com.example.packages-with-a-longer-name-than-a-line-holds", team: "EXAMPLETM1", .anchoredToApple
                )
            )] + records)),
            actorProcess: nil,
            session: .known(SessionStart(
                subject: claudeCode, project: .known(ObservedString(ConnectionSamples.longProject)), start: at(9, 12)
            )),
            owner: ServiceOwner(validated: ObservedString(ConnectionSamples.longOwner), of: ServiceKey(key)),
            firstSightings: .init(forActor: .known(sighting), forMac: .known(sighting)),
            hold: ConnectionInspection.HoldSpan(start: .known(facts.firstSeen), end: .known(facts.lastSeen))
        )
        return try content(inspection, gaps: [gap(from: at(9, 41, 0.25), to: at(9, 41, 0.5))])
    }
}

/// What the states are made with: facts, processes, subjects and services.
extension ConnectionSampleFacts {
    /// The facts of one connection that a state changes; the rest are those of one that is over and was seen before.
    struct Facts {
        let subject: Subject
        let destination: Destination
        var tool = ConnectionActivity.Tool.subjectItself
        var remote: Endpoint?
        var bytes: ByteCounts?
        var firstSeen = ConnectionSampleFacts.at(9, 41)
        var lastSeen = ConnectionSampleFacts.at(9, 41, 30)
        var firstContact: ConnectionActivity.FirstContact
        var verdict: Verdict?
        var reason: ReasonCode?
        var hold: HoldFacts?

        init(_ subject: Subject, destination: Destination) throws {
            self.subject = subject
            self.destination = destination
            firstContact = try ConnectionActivity.FirstContact(forActor: .known(false), forMac: .known(false))
        }

        func connection() throws -> ConnectionActivity {
            try ConnectionActivity(
                id: ConnectionID(),
                subject: subject,
                tool: tool,
                destination: destination,
                remote: remote.map { .known($0) } ?? .unknown(.notReported),
                direction: .known(.outbound),
                bytes: bytes.map { .known($0) } ?? .unknown(.notReported),
                firstSeen: firstSeen,
                firstSeenIsStart: true,
                lastSeen: lastSeen,
                end: ConnectionEnd(time: lastSeen, isExact: true),
                firstContact: firstContact,
                verdict: verdict,
                reason: reason,
                hold: hold,
                coverage: ConnectionCoverage(
                    existence: .exact, process: .exact, remoteAddress: .exact, hostName: .exact, bytes: .exact,
                    startAndEnd: .exact, direction: .exact
                ),
                interval: nil
            )
        }

        /// The connection with what is known of who made it and of its hold, and nothing else.
        func inspection(
            processes: ProcessChain? = nil,
            session: SessionStart? = nil,
            hold: ConnectionInspection.HoldSpan? = nil
        ) throws -> ConnectionInspection {
            let noSession: Observed<SessionStart>? = subject.session == nil ? nil : .unknown(.notReported)
            return try ConnectionInspection(
                connection: connection(),
                isBrowsers: .known(false),
                local: .unknown(.notReported),
                transport: .known(.tcp),
                processes: processes.map { .known($0) } ?? .unknown(.notReported),
                actorProcess: nil,
                session: session.map { .known($0) } ?? noSession,
                owner: nil,
                firstSightings: .init(forActor: .unknown(.notReported), forMac: .unknown(.notReported)),
                hold: hold
            )
        }
    }

    /// A process's identity: its pid and the second it started.
    struct Key {
        let key: ProcessKey

        init(_ pid: Int32, at start: Int64) {
            key = ProcessKey(pid: pid, startMicroseconds: start * 1_000_000)
        }

        static let launchd = Key(1, at: 0)
    }

    private struct Table: ProcessTable {
        let records: [ProcessKey: ObservedProcess]

        func process(_ key: ProcessKey) -> ObservedProcess? {
            records[key]
        }
    }

    private static func chain(of process: Key, in records: [ObservedProcess]) throws -> ProcessChain {
        let table = Table(records: Dictionary(uniqueKeysWithValues: records.map { ($0.key, $0) }))
        return try #require(ProcessChain(of: process.key, in: table))
    }

    private static func record(
        _ process: Key,
        parent: Key?,
        name: String,
        path: String? = nil,
        signing: SigningIdentity? = nil
    ) -> ObservedProcess {
        ObservedProcess(
            key: process.key,
            source: .demo,
            parent: parent.map { .known($0.key) } ?? .unknown(.notReported),
            ownerUserID: .known(501),
            executablePath: path.map { .known(ObservedString($0)) } ?? .unknown(.notReported),
            name: .known(ObservedString(name)),
            signing: signing.map { .known($0) } ?? .unknown(.notReported),
            workingDirectory: .unknown(.notReported),
            responsible: .unknown(.notReported),
            firstSeen: process.key.startDate,
            lastSeen: process.key.startDate,
            exit: nil
        )
    }

    private static func signing(
        _ identifier: String,
        team: String? = nil,
        isPlatform: Bool = false,
        _ validity: SignatureValidity
    ) -> SigningIdentity {
        SigningIdentity(
            signingIdentifier: ObservedString(identifier),
            teamIdentifier: team.map { ObservedString($0) },
            isPlatformBinary: isPlatform,
            isAdHoc: false,
            validity: validity
        )
    }

    /// Claude Code as the registry names it, in a session whose root is running.
    private static func agent() throws -> Subject {
        let registry = try #require(ActivityDemoTests.registry, "the bundled registry was refused")
        let entry = try #require(registry.entries.first { $0.name.untrusted == "Claude Code" })
        return try Subject(
            id: ActorID(), session: SessionID(), kind: .agent, name: .registered(entry),
            basis: Subject.Basis(strength: .observed, rule: .codeSignature, sessionRootRunning: .known(true))
        )
    }

    private static func service(
        _ key: String,
        _ name: String,
        host: String,
        _ category: String
    ) throws -> Destination {
        let host = try #require(HostName(ObservedString(host)), "not a host name")
        return try Destination(
            naming: .service(
                ServiceKey(key), name: ServiceName(validated: ObservedString(name)),
                host: .known(Destination.BoundName(host: host, source: .flow))
            ),
            claim: nil, category: CategoryKey(category), ownerKnown: true
        )
    }

    private static func gap(from start: Date, to end: Date) throws -> StreamGap {
        try StreamGap(
            stream: .connections, gap: #require(ObservationGap(from: start, to: end, reason: .fellBehind))
        )
    }

    private static func content(
        _ inspection: ConnectionInspection,
        gaps: [StreamGap] = [],
        now: Date = scenario.now
    ) throws -> InspectorContent {
        let watermark = Watermark(connections: .known(now), processes: .known(now), now: now)
        return try #require(InspectorContent(inspection, gaps: gaps, at: watermark, context: context))
    }
}
