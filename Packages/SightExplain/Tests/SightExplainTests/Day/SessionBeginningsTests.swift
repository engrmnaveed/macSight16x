// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
@testable import SightFlows
import SightNet
import Testing

/// Which sessions of a stored day are told to have started in it, and when.
///
/// Times are seconds from the day's midnight. Sight ran from 100 to 200, and runs again since 300, by a source that
/// looks every five seconds. A process's start is by the Mac's clock, and all else is stored by a clock that may be an
/// hour behind it.
struct SessionBeginningsTests {
    /// When the first process of a session began, by the kernel, and when the session was found.
    struct Row: Sendable, CustomTestStringConvertible {
        let testDescription: String
        var began: Double
        let found: Double
        /// A time in which the processes were not looked at.
        var gap: ClosedRange<Double>?
    }

    /// The wait for a signature, which is three looks.
    private static let wait: Double = FlowPipeline.signatureWait / .seconds(1)

    private static let started = [
        Row(testDescription: "found at the next look", began: 401, found: 405),
        Row(testDescription: "found at the second look, once its signature was read", began: 401, found: 410),
        Row(testDescription: "found at the third, where many signatures were read", began: 403, found: 415),
        Row(testDescription: "began soon after the first look", began: 303, found: 310),
        Row(testDescription: "began while the Mac slept", began: 450, found: 600, gap: 400 ... 600),
        Row(testDescription: "began so, its signature read later", began: 450, found: 615, gap: 400 ... 600),
        Row(testDescription: "found before that gap was over", began: 403, found: 480, gap: 400 ... 600),
        Row(testDescription: "began just after the gap", began: 601, found: 615, gap: 400 ... 600),
        Row(testDescription: "the clocks came apart by a moment", began: 406.5, found: 405),
    ]

    private static let notKnown = [
        Row(testDescription: "began before the first look of all", began: 95, found: 100),
        Row(testDescription: "began while Sight was not running", began: 250, found: 300, gap: 200 ... 300),
        Row(testDescription: "began just before Sight started again", began: 299, found: 305, gap: 200 ... 300),
        Row(testDescription: "began at the very look", began: 300, found: 305, gap: 200 ... 300),
        // It may have run something else until then.
        Row(testDescription: "found at the fourth look", began: 404, found: 420),
        Row(testDescription: "found at the fourth look after a gap", began: 450, found: 620, gap: 400 ... 600),
        // The last look before the gap may have seen it, and it ran something else then.
        Row(testDescription: "began as the gap did", began: 401, found: 600, gap: 400 ... 600),
        // The Mac's clock was set in between.
        Row(testDescription: "began after it was found", began: 410, found: 405),
        Row(testDescription: "began an hour before it was found", began: 401, found: 4005),
    ]

    @Test(arguments: started, [0, 3600.0])
    func `a session found soon after its process began started when that did`(row: Row, ahead: Double) async throws {
        let begun = try await Self.begun(Self.day([row], storedBehind: ahead), at: 5000)
        #expect(begun.map(\.start) == [Clock.at(row.began)])
        #expect(begun.map(\.isToTheSecond) == [false], "it was worked out from the looks")
    }

    @Test(arguments: notKnown, [0, 3600.0])
    func `of any other nothing is said`(row: Row, ahead: Double) async throws {
        #expect(try await Self.begun(Self.day([row], storedBehind: ahead), at: 5000).isEmpty)
    }

    /// The system gives a start time that no process can have, or one that no clock can show.
    @Test(arguments: [0, -1, Int64.min, Int64.max])
    func `one whose process has no start time that can be read is not told to have started`(start: Int64) async throws {
        var day = try Self.day([])
        day.sessions = try [Self.session(7, start: start, found: 405)]
        #expect(try await Self.begun(day, at: 5000).isEmpty)
    }

    // MARK: - Two clocks

    /// Past the wait it may have run anything first. The kernel's clock and that of the looks come apart, and by as
    /// much as goes unnoticed no start is told that lies past a limit: it can only go untold.
    @Test func `clocks that come apart by two seconds let nothing through`() async throws {
        for apart in stride(from: -2, through: 2, by: 0.25) {
            let refused = [
                // By one clock, these are a look past the wait, before the first look, and before the last look that
                // came before the gap.
                Row(testDescription: "", began: 420 - Self.wait - 0.01, found: 420),
                Row(testDescription: "", began: 299.99, found: 310),
                Row(testDescription: "", began: 399.99, found: 600, gap: 400 ... 600),
            ]
            for var row in refused {
                row.began += apart
                let begun = try await Self.begun(Self.day([row]), at: 5000)
                #expect(begun.isEmpty, "\(row.began) \(row.found) \(apart)")
            }
            // And an ordinary one, whose signature came with the second look, is told all the same.
            let ordinary = Row(testDescription: "", began: 400.01 + apart, found: 410)
            #expect(try await Self.begun(Self.day([ordinary]), at: 5000).count == 1, "\(apart)")
        }
    }

    /// Of five sessions, each found a look later after its start than the one before, by a clock that runs ahead by
    /// more and more.
    @Test func `where the looks' clock is ahead by more, starts only go untold`() async throws {
        var told = Set(1 ... 3)
        for ahead in stride(from: 0, through: 20, by: 0.5) {
            var now = Set<Int>()
            for look in 1 ... 5 {
                let row = Row(testDescription: "", began: 420.5 - Double(look) * 5 - ahead, found: 420)
                if try await !Self.begun(Self.day([row]), at: 5000).isEmpty {
                    now.insert(look)
                }
            }
            #expect(now.isSubset(of: told), "\(ahead)")
            told = now
        }
        #expect(told.isEmpty)
    }

    // MARK: - What the store has

    /// A gap in the connections, or another source's, hides no process from this one.
    @Test(arguments: [(ConnectionProviderID.sampling, FlowStream.connections), (.contentFilter, .processes)])
    func `only a gap in the processes of the source that looks is one`(
        source: ConnectionProviderID,
        stream: FlowStream
    ) async throws {
        var day = try Self.day([Row(testDescription: "", began: 450, found: 600)])
        try day.gap(400, 600, of: source, in: [stream])
        #expect(try await Self.begun(day, at: 5000).isEmpty)
    }

    /// A look came between the two gaps, and it did not find the session.
    @Test func `a gap before the last one does not count`() async throws {
        var day = try Self.day([Row(testDescription: "", began: 450, found: 700)])
        try day.gap(400, 600)
        try day.gap(600, 700)
        #expect(try await Self.begun(day, at: 5000).isEmpty)
    }

    /// The first look can come long after a start. The store then has a gap up to that look, and no look came before it
    /// that would have found the process.
    @Test(arguments: [(330.0, 305.0, 340.0), (330, 305, 345), (360, 302.5, 375)])
    func `a gap up to a first look that came late does not count`(
        look: Double, began: Double, found: Double
    ) async throws {
        var day = try Self.day([Row(testDescription: "", began: began, found: found)])
        try day.gap(200, 300)
        try day.gap(300, look, .known(.notLooking))
        #expect(try await Self.begun(day, at: 5000).isEmpty)
        day.sessions = try [Self.session(7, start: Self.microseconds(look + 1), found: look + 10)]
        #expect(try await Self.begun(day, at: 5000).map(\.start) == [Clock.at(look + 1)])
    }

    /// The looks came as ever while Sight was only at one of its limits, saw every process, and did not find it.
    @Test(arguments: [GapReason.watchLimited, .lookLimited])
    func `a time in which the looks went on does not count`(reason: GapReason) async throws {
        var day = try Self.day([Row(testDescription: "", began: 450, found: 600)])
        try day.gap(400, 600, .known(reason), in: [.processes])
        #expect(try await Self.begun(day, at: 5000).isEmpty)
    }

    @Test func `where the run that found it cannot be read, nothing is said`() async throws {
        var day = try Self.day([Self.started[0]])
        #expect(try await Self.begun(day, at: 5000).count == 1)
        day.runs = [:]
        #expect(try await Self.begun(day, at: 5000).isEmpty)
    }

    /// A crash leaves a run without an end. What began after it is not held to that run, which went on for all the day
    /// tells, but to the one that found it.
    @Test func `a session is held to the latest run, not to one that was left without an end`() async throws {
        var day = MadeDay()
        try day.open(at: 100)
        try day.read(day.open(at: 300), through: 5000)
        try day.gap(200, 300)
        day.sessions = try [Self.session(7, start: Self.microseconds(250), found: 305)]
        #expect(try await Self.begun(day, at: 5000).isEmpty)
    }

    /// Nothing tells how the processes were looked at after the last run was over.
    @Test func `one that was found when no run went on is not told to have started`() async throws {
        var day = MadeDay()
        let run = try day.open(at: 300)
        try day.end(run, at: 450)
        day.sessions = try [
            Self.session(7, start: Self.microseconds(446), found: 450),
            Self.session(8, start: Self.microseconds(447), found: 451),
        ]
        #expect(try await Self.begun(day, at: 5000).map(\.start) == [Clock.at(446)])
    }

    /// A source that is told of each start says itself which ones it saw.
    @Test func `one that a source told of every start did not see start is not told to have started`() async throws {
        var day = MadeDay()
        let run = try day.open(.contentFilter(watchOnly: true), at: 0)
        try day.read(run, through: 1000)
        day.sessions = try [
            Self.session(5, start: Self.microseconds(401), found: 405),
            Self.session(6, start: Self.microseconds(499), found: 500, isStart: true),
        ]
        let begun = try await Self.begun(day, at: 1000)
        #expect(begun.map(\.start) == [Clock.at(500)])
        #expect(begun.map(\.isToTheSecond) == [true], "it was seen to start")
    }

    /// The day and the times are the Mac's clock's, however far behind it they are stored. A session that began the day
    /// before did not start in this one, though it was found in it.
    @Test(arguments: [0, 3600.0])
    func `the sessions that started in the day are told of in time order`(storedBehind ahead: Double) async throws {
        var day = MadeDay()
        day.clockAhead = ahead
        let run = try day.open(at: -100 - ahead)
        try day.read(run, through: 100 - ahead)
        day.sessions = try [
            // The signature of the first came late, so the one that started after it was found before it.
            Self.session(3, start: Self.microseconds(52), found: 65 - ahead),
            Self.session(7, start: Self.microseconds(56), found: 60 - ahead, in: "/opt/example/work/example-app/"),
            Self.session(5, start: Self.microseconds(0), found: 20 - ahead, isStart: true),
            Self.session(6, start: Self.microseconds(1), found: 30 - ahead),
            Self.session(4, start: Self.microseconds(-1), found: 5 - ahead),
            Self.session(8, start: Self.microseconds(-14), found: -10 - ahead),
            Self.session(9, start: Self.microseconds(-14), found: -10 - ahead, isStart: true),
        ]
        let begun = try await Self.begun(day, at: 100)
        #expect(begun.map(\.start) == [20, 52, 56].map(Clock.at))
        #expect(begun.map(\.isToTheSecond) == [true, false, false])
        #expect(begun.map(\.project)
            == [.unknown(.notReported), .unknown(.notReported), .known(ObservedString("example-app"))])
        #expect(begun.allSatisfy { $0.subject.name == .observed(ObservedString("Stored Agent")) })
    }

    /// Of one whose row does not say by what rule its agent was recognized no rule is told, and so not the registry's
    /// name.
    @Test func `a session that started has the registry's name by the rule that is known of it`() async throws {
        var day = try Self.day([])
        day.sessions = try [
            Self.session(7, start: Self.microseconds(401), found: 405),
            Self.session(8, start: Self.microseconds(411), found: 415, isRuleKnown: false),
        ]
        let entry = try Registry.entry("example-agent")
        let begun = try await Self.begun(day, at: 5000, names: .made(agents: [entry]))
        #expect(begun.map(\.subject.name) == [.registered(entry), .observed(ObservedString("Stored Agent"))])
        #expect(begun.map(\.subject.basis.rule) == [.codeSignature, nil])
    }
}

// MARK: - The day

private extension SessionBeginningsTests {
    static func begun(_ day: MadeDay, at moment: Double, names: DayNames = .made) async throws -> [SessionStart] {
        var page = DayPage(over: DayStore(day), names: names)
        return try await page.read(at: moment).begun
    }

    static func day(_ rows: [Row], storedBehind ahead: Double = 0) throws -> MadeDay {
        var day = MadeDay()
        day.clockAhead = ahead
        let earlier = try day.open(at: 100 - ahead)
        try day.end(earlier, at: 200 - ahead)
        try day.read(day.open(at: 300 - ahead), through: 5000 - ahead)
        for row in rows {
            if let gap = row.gap {
                try day.gap(gap.lowerBound - ahead, gap.upperBound - ahead)
            }
            try day.sessions.append(session(7, start: microseconds(row.began), found: row.found - ahead))
        }
        return day
    }

    static func microseconds(_ time: Double) -> Int64 {
        Int64((Clock.at(time).timeIntervalSince1970 * 1_000_000).rounded())
    }

    static func session(
        _ pid: Int32,
        start: Int64,
        found: Double,
        isStart: Bool = false,
        in project: String? = nil,
        isRuleKnown: Bool = true
    ) throws -> FlowSessionRecord {
        let root = SessionRoot(
            process: ProcessKey(pid: pid, startMicroseconds: start),
            agent: AgentKey(rawValue: "example-agent"),
            rule: .codeSignature
        )
        return try FlowSessionRecord(
            id: SessionID(rawValue: MadeDay.uuid(of: [UInt8(pid)])),
            actorID: ActorID(rawValue: MadeDay.uuid(of: [1])),
            outerID: nil,
            session: FlowSession(
                rootProgram: FlowRootProgram(
                    session: root, path: .unknown(.notReported), signing: .unknown(.notReported),
                    isRuleKnown: isRuleKnown
                ),
                actor: FlowActor(of: .session(root), sessionKind: .agent, registryName: ObservedString("Stored Agent")),
                outer: nil,
                isChainComplete: true,
                project: project.map { try .known(FlowProject(id: nil, path: ObservedString($0))) } ?? .absent,
                hostName: .absent,
                firstSeen: Clock.at(found),
                firstSeenIsStart: isStart,
                end: nil
            )
        )
    }
}
