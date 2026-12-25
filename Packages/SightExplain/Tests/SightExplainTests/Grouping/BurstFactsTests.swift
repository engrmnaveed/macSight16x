// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// What a burst counts and carries: amounts, tools, hosts, first contact, times, whether it is talking now, and that
/// printing it shows nothing observed.
struct BurstFactsTests {
    static let app = BurstGrouperTests.app
    static let code = BurstGrouperTests.code

    static func parts() throws -> (Subject, Destination) {
        try BurstGrouperTests.parts()
    }

    // MARK: Amounts

    @Test func `an amount is known only when every connection ended with known counts`() throws {
        let (app, code) = try Self.parts()
        func amount(_ second: Observed<ByteCounts>, ended: Bool) throws -> Observed<ByteCounts>? {
            try BurstGrouper.group([
                Flow.ended(app, code, from: 0, to: 1),
                .connection(Flow.record(
                    subject: app,
                    destination: code,
                    bytes: second,
                    firstSeen: 2,
                    end: ended ? 3 : nil
                )),
                Flow.ended(app, code, from: 4, to: 5),
            ]).first?.bytes
        }
        let some = Observed<ByteCounts>.known(ByteCounts(sent: 1, received: 2))
        #expect(try amount(some, ended: true) == .known(ByteCounts(sent: 201, received: 402)))
        #expect(try amount(some, ended: false) == .unknown(.notReported))
        #expect(try amount(.unknown(.notReported), ended: true) == .unknown(.notReported))
        #expect(try amount(.unknown(.notCovered), ended: true) == .unknown(.notCovered))
        #expect(try amount(.unknown(.notCovered), ended: false) == .unknown(.notCovered))
    }

    @Test func `a sum stops at the largest count rather than wrapping`() throws {
        let (app, code) = try Self.parts()
        let large = Observed<ByteCounts>.known(ByteCounts(sent: UInt64.max - 1, received: 5))
        let bursts = try BurstGrouper.group([
            .connection(Flow.record(subject: app, destination: code, bytes: large, firstSeen: 0, end: 1)),
            .connection(Flow.record(subject: app, destination: code, bytes: large, firstSeen: 2, end: 3)),
        ])
        #expect(bursts.first?.bytes == .known(ByteCounts(sent: UInt64.max, received: 10)))
    }

    // MARK: Tools, hosts, first contact, times

    @Test func `tools are told apart by their bytes, named up to the limit, and the rest counted`() throws {
        let (app, code) = try Self.parts()
        let names = ["npm", "e\u{301}", "\u{E9}", "npx", "curl", "npm"]
        var inputs = try names.enumerated().map { offset, name in
            try Flow.ended(app, code, from: Double(offset), to: Double(offset) + 1, tool: .named(ObservedString(name)))
        }
        try inputs.append(Flow.ended(app, code, from: 10, to: 11, tool: .subjectItself))
        try inputs.append(Flow.ended(app, code, from: 12, to: 13, tool: .notKnown(.notCovered)))
        let tools = try #require(BurstGrouper.group(inputs).first?.tools)
        #expect(tools.named.map { Array($0.untrusted.utf8) } == ["npm", "e\u{301}", "\u{E9}", "npx"]
            .map { Array($0.utf8) })
        #expect(tools.namedLeftOut == 1)
        #expect(tools.subjectItself == 1)
        #expect(tools.notKnown == 1)
    }

    @Test func `a tool's name that was cut is another tool than the same text whole`() throws {
        let (app, code) = try Self.parts()
        let long = String(repeating: "x", count: ObservedString.byteLimit + 10)
        let cut = ObservedString(long)
        let whole = ObservedString(String(long.prefix(ObservedString.byteLimit)))
        #expect(cut.untrusted == whole.untrusted && cut.isTruncated && !whole.isTruncated)
        let tools = try #require(BurstGrouper.group([
            Flow.ended(app, code, from: 0, to: 1, tool: .named(cut)),
            Flow.ended(app, code, from: 2, to: 3, tool: .named(whole)),
        ]).first?.tools)
        #expect(tools.named.map(\.isTruncated) == [true, false])
        #expect(tools.namedLeftOut == 0)
    }

    @Test func `hosts are named up to the limit, and the rest counted`() throws {
        let app = try #require(Self.app)
        let inputs = try (0 ..< 10).map { index in
            try Flow.ended(
                app,
                Places.service("code-host", host: "h\(index).code.example"),
                from: Double(index),
                to: Double(index) + 1
            )
        }
        let hosts = try #require(BurstGrouper.group(inputs).first?.hosts)
        #expect(hosts.named.count == 8)
        #expect(hosts.leftOut == 2)
        #expect(hosts.notNamed == 0)
    }

    @Test func `a burst is a first contact when any connection in it was one`() throws {
        let (app, code) = try Self.parts()
        func contact(_ actor: Observed<Bool>, _ mac: Observed<Bool>) throws -> ConnectionActivity.FirstContact {
            try ConnectionActivity.FirstContact(forActor: actor, forMac: mac)
        }
        let bursts = try BurstGrouper.group([
            .connection(Flow.record(
                subject: app,
                destination: code,
                firstSeen: 0,
                end: 1,
                firstContact: contact(.known(true), .known(false))
            )),
            .connection(Flow.record(
                subject: app,
                destination: code,
                firstSeen: 2,
                end: 3,
                firstContact: contact(.unknown(.notReported), .unknown(.notReported))
            )),
            .connection(Flow.record(
                subject: app,
                destination: Places.host("x.example"),
                firstSeen: 4,
                end: 5,
                firstContact: contact(.known(false), .unknown(.notCovered))
            )),
        ])
        #expect(bursts.map(\.firstContact) == [
            Burst.FirstContacts(forActor: .known(true), forMac: .unknown(.notReported)),
            Burst.FirstContacts(forActor: .known(false), forMac: .unknown(.notCovered)),
        ])
    }

    @Test func `a burst carries its first sighting, its newest connection's and its last activity`() throws {
        let (app, code) = try Self.parts()
        let bursts = try BurstGrouper.group([
            .connection(Flow.record(subject: app, destination: code, firstSeen: 10, firstSeenIsStart: false, end: 50)),
            .connection(Flow.record(subject: app, destination: code, firstSeen: 20, end: 25)),
            .connection(Flow.record(subject: app, destination: code, firstSeen: 30, end: 40)),
        ])
        let burst = try #require(bursts.first)
        #expect(burst.firstSighting == Burst.Sighting(time: Clock.at(10), isStart: false))
        #expect(burst.newestSighting == Burst.Sighting(time: Clock.at(30), isStart: true))
        #expect(burst.lastActivity == Clock.at(50))
    }

    @Test func `an end after the last sighting is the burst's last activity`() throws {
        let (app, code) = try Self.parts()
        let bursts = try BurstGrouper.group([
            .connection(Flow.record(subject: app, destination: code, firstSeen: 0, lastSeen: 5, end: 9)),
            Marks.watermark(68.5),
        ])
        #expect(bursts.first?.lastActivity == Clock.at(9))
        #expect(bursts.first?.seal == nil)
    }

    /// An end that was seen is when the connection was over. One that was not is when a look found it gone, which is
    /// activity of the burst and says nothing of until when it was open.
    @Test(arguments: [(true, 40.0), (false, 25)])
    func `a burst was last known to be open at a last sighting or an end that was seen`(
        isSeen: Bool, last: Double
    ) throws {
        let (app, code) = try Self.parts()
        let record = Record(app, code).with {
            ($0.firstSeen, $0.lastSeen, $0.end, $0.endIsExact) = (10, 25, 40, isSeen)
        }
        let earlier = Record(app, code).with { ($0.firstSeen, $0.lastSeen, $0.end) = (12, 15, 20) }
        for inputs in try [[record.input], [record.open(at: 10).input, record.input, earlier.input]] {
            let burst = try #require(BurstGrouper.group(inputs).first)
            #expect(burst.lastKnownOpen == Clock.at(last))
            #expect(burst.lastActivity == Clock.at(40))
        }
    }

    // MARK: Talking now

    @Test func `a burst reads as talking only while an open connection was seen within its interval`() throws {
        let (app, code) = try Self.parts()
        var grouper = BurstGrouper()
        try grouper.apply([
            .connection(Flow.record(
                subject: app,
                destination: code,
                firstSeen: 0,
                lastSeen: 10,
                interval: .seconds(5)
            )),
            .connection(Flow.record(subject: app, destination: code, firstSeen: 4, lastSeen: 8, interval: .seconds(1))),
        ])
        let burst = try #require(grouper.bursts.first)
        #expect(burst.talking == .through(Clock.at(17)))
        #expect(burst.isTalking(at: Marks.watermark(at: 17)))
        #expect(!burst.isTalking(at: Marks.watermark(at: 17.001)))
        let unread = Watermark(connections: .unknown(.notCovered), processes: .known(Clock.at(1)), now: Clock.at(1))
        #expect(!burst.isTalking(at: unread))
    }

    @Test func `a connection from a provider that reports every change talks while it is open, until a gap`() throws {
        let (app, code) = try Self.parts()
        var grouper = BurstGrouper()
        try grouper.apply([.connection(Flow.record(subject: app, destination: code, firstSeen: 0))])
        #expect(grouper.bursts.first?.talking == .whileOpen)
        #expect(grouper.bursts.first?.isTalking(at: Marks.watermark(at: 10000)) == true)
        try grouper.apply([Marks.gap(20, 30)])
        #expect(grouper.bursts.first?.talking == nil)
        #expect(grouper.bursts.first?.openConnections == 1)
    }

    // MARK: Printing

    @Test func `printing a burst or an input shows no observed text`() throws {
        let (app, code) = try Self.parts()
        let input = try Flow.ended(app, code, from: 0, to: 1, tool: .named(ObservedString("secret-tool")))
        let burst = try #require(BurstGrouper.group([input]).first)
        for text in [
            "\(burst)", String(reflecting: burst), "\(input)", "\(burst.tools)", "\(burst.hosts)",
            String(reflecting: burst.tools),
        ] {
            #expect(!text.contains("secret-tool"))
            #expect(!text.contains("code.example"))
            #expect(!text.contains("app-a"))
        }
        var dumped = ""
        dump(burst, to: &dumped)
        #expect(!dumped.contains("code.example"))
    }

    @Test func `the configuration's starting values, and out-of-range values brought inside`() {
        let standard = BurstGrouper.Configuration.standard
        #expect(standard.quiet == .seconds(60))
        #expect(standard.span == .seconds(600))
        #expect(standard.openBurstsPerSubjectAndClass == 64)
        #expect(standard.openBursts == 4096)
        #expect(standard.tools == 4)
        #expect(standard.hosts == 8)
        #expect(standard.talkingAllowance == .seconds(2))
        let clamped = BurstGrouper.Configuration(
            quiet: .seconds(-1), span: .seconds(-1), openBurstsPerSubjectAndClass: 0, openBursts: -3, tools: 0,
            hosts: 0, talkingAllowance: .seconds(-2)
        )
        #expect(clamped.quiet == .zero && clamped.span == .zero && clamped.talkingAllowance == .zero)
        #expect(clamped.openBurstsPerSubjectAndClass == 1 && clamped.openBursts == 1)
        #expect(clamped.tools == 1 && clamped.hosts == 1)
        #expect(BurstGrouper.openConnectionLimit == ProviderStream.openRecordLimit)
    }
}
