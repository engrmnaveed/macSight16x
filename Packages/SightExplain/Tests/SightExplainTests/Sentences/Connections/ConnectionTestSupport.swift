// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

// What the connection template tests build from: the sample day's bursts, as grouped, and bursts made directly with
// one fact changed, to reach a rule the sample day does not.

/// The context the tests word bursts in: the guide's US English numbers, the bundled suffix list, and the fixture
/// registry's reserved names.
enum Words {
    static let context = SentenceContext(
        reserved: Registry.reserved,
        suffixes: Suffixes.bundled,
        formatter: Formats.formatter
    )

    /// A burst's sentence at a depth, read at `watermark`, in a reading: the plain one, as a caller gets it by default.
    static func text(
        _ burst: Burst,
        _ depth: Depth = .glance,
        at watermark: Watermark = SampleTime.watermark(SampleTime.now),
        _ kind: SentenceReading.Kind = .plain
    ) -> String? {
        Sentence.connection(burst, at: watermark, depth: depth, context: context)?.reading(kind).text
    }

    /// A burst's sentence at a depth in the styled reading, which quotes only a name with punctuation, as the copy
    /// guide's sentences read.
    static func styled(_ burst: Burst, _ depth: Depth = .glance) -> String? {
        text(burst, depth, .styled)
    }
}

extension SampleDay {
    /// The one burst whose first sighting falls in a minute of the guide's timeline, as the store has it at `time`.
    func burst(_ minute: String, through time: Date = SampleTime.now) throws -> Burst {
        let bursts = bursts(through: time).filter { SampleDayBurstsTests.minute($0.firstSighting.time) == minute }
        return try #require(bursts.count == 1 ? bursts.first : nil, "not one burst at \(minute)")
    }
}

/// Bursts made directly, with every fact given and one changed by a test.
enum Bursts {
    static let start = SampleTime.at(9, 0)

    static func make(
        id: UInt64 = 1,
        subject: Subject,
        destination: Destination,
        line: Burst.Line = .flowing,
        connections: Int = 1,
        untracked: Int = 0,
        bytes: Observed<ByteCounts> = .known(ByteCounts(sent: 2_100_000, received: 38000)),
        acrossGap: Int = 0,
        first: Date = start,
        newest: Date? = nil,
        lastActivity: Date? = nil,
        open: Int = 0,
        talking: Burst.Talking? = nil,
        firstContact: Observed<Bool> = .known(false),
        notOutbound: Int = 0,
        tools: [String] = [],
        subjectItself: Int? = nil,
        notKnown: Int = 0,
        toolsLeftOut: Int = 0,
        hosts: [HostName] = [],
        hostsLeftOut: Int = 0,
        seal: Burst.Seal? = nil,
        unsealed: Bool = false,
        decisions: Burst.Decisions? = nil,
        remote: Observed<Endpoint> = .unknown(.notReported)
    ) -> Burst {
        Burst(
            id: BurstID(serial: id),
            subject: subject,
            destination: destination,
            line: line,
            connections: connections,
            untracked: untracked,
            bytes: bytes,
            acrossGap: acrossGap,
            firstSighting: Burst.Sighting(time: first, isStart: true),
            newestSighting: Burst.Sighting(time: newest ?? first, isStart: true),
            lastActivity: lastActivity ?? first.addingTimeInterval(5),
            lastKnownOpen: lastActivity ?? first.addingTimeInterval(5),
            openConnections: open,
            talking: talking,
            firstContact: Burst.FirstContacts(forActor: firstContact, forMac: firstContact),
            notKnownOutbound: notOutbound,
            tools: Burst.Tools(
                named: tools.map(ObservedString.init),
                namedLeftOut: toolsLeftOut,
                subjectItself: subjectItself ?? (tools.isEmpty ? connections : 0),
                notKnown: notKnown
            ),
            hosts: Burst.Hosts(
                named: hosts,
                leftOut: hostsLeftOut,
                notNamed: max(0, connections - hosts.count - hostsLeftOut)
            ),
            seal: unsealed ? nil : seal ?? Burst.Seal(reason: .quiet, time: first.addingTimeInterval(65)),
            decisions: decisions ?? Burst.Decisions(
                passedInScope: connections,
                passedOtherwise: 0,
                noted: 0,
                held: 0,
                stopped: 0,
                notDecided: 0
            ),
            remote: remote
        )
    }

    static func hold(
        _ outcome: HoldFacts.Outcome,
        attempted: Observed<UInt64> = .known(1_200_000),
        gapInside: Bool = false
    ) -> Burst.Line {
        .held(Burst.Hold(id: HoldID(), outcome: outcome, attempted: attempted, gapInside: gapInside))
    }
}

/// The guide's sample destinations, and made-up ones.
enum Destinations {
    static func github() throws -> Destination {
        try DestinationTests.service("github", "GitHub", host: "api.github.com", category: "code-hosting")
    }

    static func npm() throws -> Destination {
        try DestinationTests.service("npm", "npm", host: "registry.npmjs.org", category: "package-registries")
    }

    static func telemetry() throws -> Destination {
        try #require(ConnectionActivityTests.samples[5].build().first).destination
    }

    static func drop() throws -> Destination {
        try Places.host("files.drop.example")
    }

    static let codexAddress = InternetAddress.ipv4(203, 0, 113, 42)
}
