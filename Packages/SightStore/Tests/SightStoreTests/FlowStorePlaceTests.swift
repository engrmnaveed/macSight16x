// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightFlows
@testable import SightStore
import Testing

/// A listed browser's place covers a program only by that program's own signature, in the store as in the pipeline
/// (store.md §15.8): what the browser's own programs reached is neither stored nor left, and a program that somebody
/// put into the browser, or had it start, keeps its places.
struct FlowStorePlaceTests {
    /// Each program under each name, with a process, a place and a connection of its own.
    private static let each = PlaceProgram.allCases.flatMap { program in
        PlaceProgram.Name.allCases.map { (program: program, name: $0) }
    }

    private static func flows(joinFlags: JoinFlags = []) throws -> [MadeFlow] {
        try each.enumerated().map { index, made in
            let number = UInt8(index + 1)
            return try MadeFlow.seen(
                number, at: Double(number), to: number,
                made.program.attribution(as: made.name, 5000 + Int32(number), joinFlags: joinFlags)
            )
        }
    }

    /// The connections, by number, that say where they went.
    private static func kept(_ fixture: FlowStoreFixture) async throws -> [Int] {
        let left = "SELECT substr(hex(connection), -2) FROM flow WHERE destination IS NOT 1 ORDER BY id"
        return try await numbers(left, fixture)
    }

    private static func numbers(_ sql: String, _ fixture: FlowStoreFixture) async throws -> [Int] {
        try await fixture.rows(sql).compactMap { $0.first.flatMap { Int($0, radix: 16) } }
    }

    /// Those that may, by who made each.
    private static let mayBeKept = each.indices.filter { each[$0].program.isKept(as: each[$0].name) }.map { $0 + 1 }

    // MARK: - What is refused, and what is cleared

    /// The pipeline hands over none that is refused, so a refusal is a slip that is lost and not stored. Were one
    /// refused that the pipeline does hand over, the whole connection would be lost.
    @Test func `the store refuses a far end that a browser's place covers or may, and takes any other`() async throws {
        let fixture = try await FlowStoreFixture.make()
        for (made, flow) in try zip(Self.each, Self.flows()) {
            let batch = try FlowBatch(changes: [flow.opened(fixture.looks)])
            let refusal = try await fixture.refusal(of: batch, by: PlaceProgram.browsers)
            #expect((refusal == nil) == made.program.isKept(as: made.name), "\(made)")
            #expect(refusal == nil || refusal == "browserFarEnd", "\(made)")
        }
    }

    @Test func `a revision that would keep such a far end is refused too`() async throws {
        let fixture = try await FlowStoreFixture.make()
        for (made, flow) in try zip(Self.each, Self.flows(joinFlags: .provisional)) {
            try await fixture.write(flow.opened(fixture.looks))
            let final = try made.program.attribution(as: made.name, 5000 + Int32(flow.number), joinFlags: .revised)
            let batch = try FlowBatch(changes: [flow.revised(final)])
            let refusal = try await fixture.refusal(of: batch, by: PlaceProgram.browsers)
            #expect((refusal == nil) == made.program.isKept(as: made.name), "\(made)")
        }
    }

    /// The same goes for what is stored from before the browser joined the list, under whatever name: what would be
    /// refused now is cleared, and nothing else is.
    @Test func `a list clears what the store would refuse by it, and a second time nothing`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.ageContactHistory()
        try await fixture.open(Self.flows())
        try await fixture.rollOnly()
        #expect(try await Self.kept(fixture) == Array(1 ... Self.each.count))
        let result = try await fixture.store.scrubFarEnds(of: PlaceProgram.browsers)
        #expect(result.connections == Self.each.count - Self.mayBeKept.count)
        #expect(try await Self.kept(fixture) == Self.mayBeKept)

        // Each went to a place of its own.
        let places = "SELECT substr(hex(key), -2) FROM destination WHERE id > 1 ORDER BY key"
        #expect(try await Self.numbers(places, fixture) == Self.mayBeKept)
        #expect(try await fixture.number("SELECT count(*) FROM contact") == Self.mayBeKept.count)

        let once = try await fixture.contents()
        #expect(try await fixture.store.scrubFarEnds(of: PlaceProgram.browsers)
            == FlowScrubResult(connections: 0, compaction: .notOwed))
        #expect(try await fixture.store.clearPrograms() == nil)
        #expect(try await fixture.contents() == once)
    }

    /// It connected under the app's name before the app joined the list, and under its own since. Of an unread one the
    /// second stays, as the pipeline let it be stored, and so it does of one whose signature is not valid. One that the
    /// browser's team signed is known by the first for the browser's, and loses both. It makes no difference whether
    /// the app keeps anything.
    @Test(arguments: [PlaceProgram.toolUnread, .toolBroken, .updater, .tool], [false, true])
    func `a process with connections under both names is asked about each`(
        program: PlaceProgram, isPlantedThere: Bool
    ) async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.open([
            MadeFlow.seen(1, at: 5, to: 1, program.attribution(as: .app, 5001)),
            MadeFlow.seen(2, at: 6, to: 2, program.attribution(as: .itself, 5001)),
        ])
        if isPlantedThere {
            try await fixture.open([MadeFlow.seen(3, at: 7, to: 3, PlaceProgram.planted.attribution(as: .app, 5003))])
        }
        try await fixture.store.scrubFarEnds(of: PlaceProgram.browsers)
        let own = switch program {
        case .toolUnread, .toolBroken: [2]
        case .updater: [Int]()
        default: [1, 2]
        }
        #expect(try await Self.kept(fixture) == own + (isPlantedThere ? [3] : []))
        #expect(try await fixture.store.clearPrograms() == nil)
    }

    /// With nobody known to sign there is nothing else to know a browser's programs by.
    @Test func `where nobody is known to sign, whatever is there or was started by it goes`() async throws {
        let list = BrowserList(bundlePaths: [ObservedString(PlaceProgram.app)], signatures: [])
        let fixture = try await FlowStoreFixture.make()
        try await fixture.open(Self.flows())
        try await fixture.store.scrubFarEnds(of: list)
        let isElsewhere = { (made: (program: PlaceProgram, name: PlaceProgram.Name)) in
            [.updater, .tool, .toolUnread, .toolBroken].contains(made.program) && made.name != .app
        }
        #expect(try await Self.kept(fixture) == Self.each.indices.filter { isElsewhere(Self.each[$0]) }.map { $0 + 1 })
    }

    // MARK: - What an actor keeps

    private static let name = "CASE key_kind WHEN 1 THEN 'app' WHEN 2 THEN 'itself' ELSE key_kind END"

    /// Where an actor's contacts, minutes and hours say that it was: by the last byte of a place's key, and by the
    /// class of an hour's places. 1 and 3 are what is not kept.
    private static func left(_ fixture: FlowStoreFixture) async throws -> [[String]] {
        try await fixture.rows("""
        SELECT 'contact', \(name), substr(hex(destination.key), -2), 1 FROM contact
          JOIN actor ON actor.id = contact.actor JOIN destination ON destination.id = contact.destination
        UNION ALL SELECT 'minute', \(name), CASE destination WHEN 1 THEN '-' ELSE substr(hex(destination.key), -2) END,
          connections FROM flow_minute
          JOIN actor ON actor.id = flow_minute.actor JOIN destination ON destination.id = flow_minute.destination
        UNION ALL SELECT 'hour', \(name), CASE class WHEN 3 THEN '-' ELSE '' || class END, connections FROM flow_hour
          JOIN actor ON actor.id = flow_hour.actor
        ORDER BY 1, 2, 3
        """)
    }

    /// A store in which two connections an hour apart were made of a program under a name, and one of a planted one
    /// under the browser's name if so asked, all of them rolled up. The program's first is gone by its age, or both.
    private static func aged(
        _ program: PlaceProgram, as name: PlaceProgram.Name, isAnyLeft: Bool, isPlantedThere: Bool = false
    ) async throws -> FlowStoreFixture {
        let fixture = try await FlowStoreFixture.make()
        let own = try [(UInt8(1), 5.0), (2, 3700)].map { number, second in
            try MadeFlow.seen(number, at: second, to: number, program.attribution(as: name, 5001))
        }
        let planted = try MadeFlow.seen(3, at: 7300, to: 3, PlaceProgram.planted.attribution(as: .app, 5003))
        try await fixture.open(own + (isPlantedThere ? [planted] : []))
        try await fixture.rollOnly()
        try await fixture.forget(isAnyLeft ? [own[0]] : own)
        return fixture
    }

    /// Nothing says any more which program made them. As the app is a browser, they are taken for the browser's.
    @Test(arguments: [true, false])
    func `a browser's contacts and hours go though its connections are gone`(isAnyLeft: Bool) async throws {
        let fixture = try await Self.aged(.own, as: .app, isAnyLeft: isAnyLeft)
        try await fixture.store.scrubFarEnds(of: PlaceProgram.browsers)
        #expect(try await Self.left(fixture) == [
            ["hour", "app", "-", "1"], ["hour", "app", "-", "1"],
            ["minute", "app", "-", "1"], ["minute", "app", "-", "1"],
        ])
        #expect(try await fixture.number("SELECT count(*) FROM destination") == 1)
    }

    /// The same where somebody's program connected under the app's name as well, whether a connection of the browser's
    /// own is still there to be cleared or not. The planted one keeps what its own connection shows.
    @Test(arguments: [true, false])
    func `they go too where the app has somebody's program, which keeps its own`(isAnyLeft: Bool) async throws {
        let fixture = try await Self.aged(.own, as: .app, isAnyLeft: isAnyLeft, isPlantedThere: true)
        let result = try await fixture.store.scrubFarEnds(of: PlaceProgram.browsers)
        #expect(result.connections == (isAnyLeft ? 1 : 0))
        #expect(try await Self.kept(fixture) == [3])
        #expect(try await Self.left(fixture) == [
            ["contact", "app", "03", "1"],
            ["hour", "app", "-", "1"], ["hour", "app", "-", "1"], ["hour", "app", "0", "1"],
            ["minute", "app", "-", "1"], ["minute", "app", "-", "1"], ["minute", "app", "03", "1"],
        ])
        #expect(try await fixture.rows("SELECT hex(key) FROM destination WHERE id > 1") == [["01CB007103"]])
        #expect(try await fixture.store.scrubFarEnds(of: PlaceProgram.browsers).compaction == .notOwed)
    }

    /// Everything that the app's contacts and hours say is shown by connections that stay.
    @Test func `an app that only somebody's program connected for loses nothing`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.open([
            MadeFlow.seen(1, at: 5, to: 1, PlaceProgram.planted.attribution(as: .app, 5001)),
            MadeFlow.seen(2, at: 3700, to: 2, PlaceProgram.tool.attribution(as: .app, 5002)),
        ])
        try await fixture.rollOnly()
        let before = try await fixture.contents()
        #expect(try await fixture.store.scrubFarEnds(of: PlaceProgram.browsers)
            == FlowScrubResult(connections: 0, compaction: .notOwed))
        #expect(try await fixture.contents() == before)
    }

    /// Its row is there only because the program is not the browser's. Each start names the list again, and would
    /// otherwise wear away what is stored of it.
    @Test(arguments: [true, false])
    func `a planted program's own row keeps its old contacts and hours`(isAnyLeft: Bool) async throws {
        let fixture = try await Self.aged(.planted, as: .itself, isAnyLeft: isAnyLeft)
        let before = try await fixture.contents()
        #expect(try await Self.left(fixture).count == 6)
        #expect(try await fixture.store.scrubFarEnds(of: PlaceProgram.browsers)
            == FlowScrubResult(connections: 0, compaction: .notOwed))
        #expect(try await fixture.contents() == before)
    }

    /// Another process of it nobody could read. What is stored of that one's goes, and with it what may have been its.
    @Test func `an unread process of a planted program costs the row what nothing else shows`() async throws {
        let fixture = try await Self.aged(.planted, as: .itself, isAnyLeft: true)
        let read = try PlaceProgram.planted.process(5002)
        let unread = try Made.attribution(
            of: .program(path: ObservedString(PlaceProgram.planted.path)),
            process: FlowProcess(
                key: read.key, path: read.path, name: read.name, signing: .unknown(.notReported),
                parent: read.parent, account: read.account
            )
        )
        try await fixture.open([MadeFlow.seen(4, at: 7300, to: 4, unread)])
        #expect(try await fixture.store.scrubFarEnds(of: PlaceProgram.browsers).connections == 1)
        #expect(try await Self.kept(fixture) == [2])
        #expect(try await Self.left(fixture) == [
            ["contact", "itself", "02", "1"], ["hour", "itself", "-", "1"], ["hour", "itself", "0", "1"],
            ["minute", "itself", "-", "1"], ["minute", "itself", "02", "1"],
        ])
    }

    /// Nothing would find it by a process, so the app goes as one of which nothing is known.
    @Test func `a connection of the app's that names no process takes the rest along`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.open([
            MadeFlow.seen(1, at: 5, to: 1, PlaceProgram.planted.attribution(as: .app, 5001)),
            MadeFlow.seen(2, at: 6, to: 2, PlaceProgram.own.attribution(as: .app, 5002)),
        ])
        try await fixture.damage("UPDATE flow SET process = NULL, process_unknown = 2 WHERE id = 2")
        #expect(try await fixture.store.scrubFarEnds(of: PlaceProgram.browsers).connections == 2)
    }

    // MARK: - Who was there first

    /// The browser that goes whole and the one that goes in part leave nothing of who came first at a place, whichever
    /// of them was there before the other.
    @Test(arguments: [true, false])
    func `two browsers cleared together leave a later one as the first`(isWholeFirst: Bool) async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.ageContactHistory()
        let whole = try Made.app("/Applications/Whole.app", process: PlaceProgram.own.process(5001))
        let part = try PlaceProgram.own.attribution(as: .app, 5002)
        let browsers = isWholeFirst ? [whole, part] : [part, whole]
        let last = try MadeFlow.seen(4, at: 8, to: 1, Made.app(named: "Other", 6000))
        try await fixture.open([
            MadeFlow.seen(1, at: 5, to: 1, browsers[0]), MadeFlow.seen(2, at: 6, to: 1, browsers[1]),
            MadeFlow.seen(3, at: 7, to: 9, PlaceProgram.planted.attribution(as: .app, 5003)), last,
        ])
        #expect(try await fixture.record(last).firstContact.forMac == .known(false))
        let list = PlaceProgram.browsers.union(BrowserList(
            bundlePaths: [ObservedString("/Applications/Whole.app")], signer: .team("BROWSERTEAM"), signatures: []
        ))
        #expect(try await fixture.store.scrubFarEnds(of: list).connections == 2)
        #expect(try await Self.kept(fixture) == [3, 4])
        #expect(try await fixture.record(last).firstContact.forMac == .known(true))
        let next = try await fixture.rows("SELECT next_rev FROM flow_progress")
        #expect(try await next == fixture.rows("SELECT max(rev) + 1 FROM flow"), "each one taken is a connection's")
    }

    // MARK: - Erasing

    @Test func `an erase takes what the clearing kept`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.open(Self.flows())
        try await fixture.rollOnly()
        try await fixture.store.scrubFarEnds(of: PlaceProgram.browsers)
        #expect(try await Self.kept(fixture) == Self.mayBeKept)
        try await fixture.store.eraseActivity(at: Made.time(500))
        for table in FlowRows.tables where !["destination", "flow_progress"].contains(table) {
            #expect(try await fixture.number("SELECT count(*) FROM \(table)") == 0, "\(table)")
        }
        #expect(try await fixture.rows("SELECT hex(key) FROM destination") == [["04"]])
    }
}

/// A program in the browser's place of which something was read and nothing confirmed.
extension FlowStorePlaceTests {
    /// What was stored of it while the browser was on no list, or by an earlier rule: under its own name, or under the
    /// browser's. The next clearing takes all of it, and no later list brings any of it back or lets more in.
    @Test(arguments: PlaceProgram.unconfirmed, [PlaceProgram.Name.itself, .app])
    func `in the browser's place a program with no confirmed signature leaves no place in any table`(
        program: PlaceProgram, name: PlaceProgram.Name
    ) async throws {
        let fixture = try await FlowStoreFixture.make()
        let who = try program.attribution(as: name, 5001)
        try await fixture.open([MadeFlow.seen(1, at: 5, to: 1, who), MadeFlow.seen(2, at: 3700, to: 2, who)])
        try await fixture.rollOnly()
        #expect(try await Self.left(fixture).count == 6)
        let row = name == .app ? "app" : "itself"
        let nothing = [
            ["hour", row, "-", "1"], ["hour", row, "-", "1"], ["minute", row, "-", "1"], ["minute", row, "-", "1"],
        ]
        #expect(try await fixture.store.scrubFarEnds(of: PlaceProgram.browsers).connections == 2)
        // The browser leaves the list, and comes back with another beside it.
        let more = BrowserList(bundlePaths: [ObservedString("/Applications/Other.app")], signatures: [])
        for list in [Made.unrelated, PlaceProgram.browsers.union(more), PlaceProgram.browsers] {
            #expect(try await fixture.store.scrubFarEnds(of: list).connections == 0)
            #expect(try await Self.kept(fixture).isEmpty)
            #expect(try await Self.left(fixture) == nothing)
            #expect(try await fixture.number("SELECT count(*) FROM destination") == 1)
        }
        let later = try FlowBatch(changes: [MadeFlow.seen(3, at: 7300, to: 3, who).opened(fixture.looks)])
        #expect(try await fixture.refusal(of: later, by: PlaceProgram.browsers) == "browserFarEnd")
    }

    /// What connects for Safari's pages lies in no listed place, and its row does not say that it is macOS's. By what
    /// its file is called a clearing finds it, and leaves the same program under another file's name alone.
    @Test func `an unconfirmed program outside a place goes where its file is called like a listed one of macOS's`(
    ) async throws {
        let list = Made.unrelated.union(BrowserList(bundlePaths: [], signatures: [BrowserSignature(
            teamIdentifier: nil, signingIdentifier: "com.example.web-part", programName: "web-part"
        )]))
        let fixture = try await FlowStoreFixture.make()
        let signing = Made.signing("com.example.web-part", team: nil, validity: .invalid)
        try await fixture.open(["/usr/libexec/web-part", "/usr/libexec/another"].enumerated().map { index, path in
            let process = try Made.process(5001 + Int32(index))
                .with(path: .known(ObservedString(path)), signing: .known(signing))
            let number = UInt8(index + 1)
            return try MadeFlow.seen(number, at: 5, to: number, Made.attribution(of: .system, process: process))
        })
        #expect(try await fixture.store.scrubFarEnds(of: list).connections == 1)
        #expect(try await Self.kept(fixture) == [2])
        #expect(try await fixture.store.clearPrograms() == nil)
    }

    /// The row keeps the first signature that was read. What a clearing would then take, nothing stores.
    @Test func `a signature that is confirmed later keeps nothing beside a row that has it unconfirmed`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let broken = PlaceProgram.broken
        try await fixture.store.scrubFarEnds(of: PlaceProgram.browsers)
        let first = try MadeFlow.seen(1, at: 5, to: 1, broken.attribution(as: .itself, 5001))
        try await fixture.write(first.opened(fixture.looks, farEndNotKept: true))
        let confirmed = try broken.process(5001).with(signing: .known(Made.signing("com.example.tool")))
        let who = try Made.attribution(of: .program(path: ObservedString(broken.path)), process: confirmed)
        let second = try MadeFlow.seen(2, at: 6, to: 2, who)
        try await fixture.write(second.opened(fixture.looks))
        #expect(try await fixture.record(second).facts.isFarEndNotKept)
        #expect(fixture.store.farEndsLeftOut == 1)
        #expect(try await fixture.store.clearPrograms() == nil, "nothing is left to find")
    }
}
