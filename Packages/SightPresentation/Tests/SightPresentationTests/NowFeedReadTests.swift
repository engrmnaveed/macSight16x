// SPDX-License-Identifier: Apache-2.0

import Foundation
import Observation
import SightCore
import SightExplain
@testable import SightPresentation
@testable import SightUI
import SightVitals
import Testing

/// When the Now section reads, claims and publishes (views.md §16.5): only in sight, a read of the day whole in one
/// turn, the vitals apart from it, and the status at once where it rests on no read. `ActorsReadsTests` has the rules
/// of when a read counts.
@Suite(.hangCeiling)
@MainActor
struct NowFeedReadTests {
    typealias Stage = NowStage

    static let quiet = GlanceStatus(
        sentence: "All quiet.", detail: "2 agents are working. Nothing new since 09:40."
    )
    static let held = GlanceStatus(sentence: "One thing needs you now.", detail: nil)
    static let laptop = MeterSources.all.union([BatteryMetric.source])

    /// The pages that a view of a feed gets to draw, the first as it begins to follow it.
    @MainActor
    private final class Pages {
        private(set) var seen: [NowPage] = []

        func follow(_ feed: NowFeed) {
            withObservationTracking {
                seen.append(feed.page)
            } onChange: {
                Task { @MainActor in self.follow(feed) }
            }
        }
    }

    // MARK: In sight and out of it

    /// Nothing is made of a day nobody looks at: it is asked for once, as Now first shows.
    @Test func `before Now is seen nothing is asked for, read or claimed`() async throws {
        let (source, asked) = try (Stage.sample(), CallCount())
        let stage = Stage(source: {
            asked.add()
            return source
        })
        stage.feed.dayHasNewData()
        stage.feed.setShown(false)
        #expect(asked.value == 0 && stage.claims.made.isEmpty && stage.feed.vitalsBuilt == 0)
        #expect(stage.feed.page == NowPage(status: nil, content: .loading(.workingNow)))
        #expect(stage.figures == Array(repeating: "[not read yet]", count: 5), "each tile is there at its size")
        await stage.show()
        await stage.turn(at: 1)
        stage.feed.setShown(false)
        await stage.show()
        #expect(asked.value == 1 && stage.feed.reads.started == 1)
    }

    /// The four tiles' sources, and the fourth is the disk on a Mac without a battery. No processes and no connections.
    @Test(arguments: [true, false])
    func `in sight it claims its tiles' sources alone, and out of it nothing`(hasBattery: Bool) async throws {
        let fourth = hasBattery ? BatteryMetric.source : DiskSpaceMetrics.source
        let table = hasBattery ? GlanceTable.laptop : GlanceTable.desktop
        let stage = try Stage(table: table, source: Stage.source(seenBy: .everything))
        await stage.show()
        await stage.turn(at: 1)
        let claim = AttentionBoard.Claim(sources: MeterSources.all.union([fourth]))
        #expect(stage.claims.made == [AttentionBoard.Claim(sources: MeterSources.all), claim])
        stage.feed.setShown(false)
        #expect(stage.claims.made.last == AttentionBoard.Claim.none)
        await stage.show()
        #expect(stage.claims.made.suffix(2) == [.none, claim], "what its tiles have is known by now")
        stage.feed.close()
        #expect(stage.claims.made.last == AttentionBoard.Claim.none && stage.claims.made.count == 5)
    }

    /// Out of sight for less than a minute, what was shown is there still. Later than that it loads, and the tiles
    /// with it: neither may say of now what was so then.
    @Test(arguments: [(59.0, false), (60, true), (-60, true)])
    func `back in sight it shows what is less than a minute old`(second: Double, loads: Bool) async throws {
        let gate = Gate()
        let stage = try Stage(source: Stage.source(seenBy: .everything, gate: gate))
        await stage.provider.record(MeterSample.cpu(0.23, at: AgentsDay.now))
        await stage.connect(.connected)
        async let shown: Void = stage.show()
        await gate.waitForArrivals(1)
        await gate.letOneThrough()
        await shown
        let (page, vitals) = (stage.feed.page, stage.feed.vitals)
        #expect(page.status == Self.quiet && stage.figures.first == "23%")
        stage.feed.setShown(false)
        #expect(stage.feed.page == page && stage.feed.vitals == vitals)
        stage.clock.set(AgentsDay.now.addingTimeInterval(second))
        let taken = await stage.turns.taken
        stage.feed.setShown(true)
        #expect((stage.figures.first == "[not read yet]") == loads)
        let first = loads ? NowPage(status: nil, content: .loading(.workingNow)) : page
        #expect(stage.feed.page == first, "before anything is read")
        await stage.turns.waitUntilTaken(taken + 1)
        #expect(stage.feed.page == first)
        #expect(stage.feed.reads.started == (loads ? 2 : 1))
        if loads {
            await gate.waitForArrivals(2)
            await gate.letOneThrough()
            await stage.settle()
            #expect(stage.feed.page.status?.sentence == "All quiet.")
        }
    }

    /// The window can go while the vitals or the day are read. Nothing of either is shown then.
    @Test func `closed while it reads, nothing of it is shown`() async throws {
        let gate = Gate()
        let stage = try Stage(source: Stage.source(seenBy: .everything, gate: gate))
        await stage.provider.record(MeterSample.cpu(0.23, at: AgentsDay.now))
        await stage.provider.hold()
        stage.feed.setShown(true)
        await stage.provider.waitUntilHeld()
        stage.feed.setShown(false)
        await stage.provider.release()
        await stage.turns.waitUntilTaken(1)
        #expect(stage.feed.vitalsBuilt == 0 && stage.feed.reads.started == 0)

        stage.feed.setShown(true)
        await gate.waitForArrivals(1)
        #expect(stage.figures.first == "23%")
        stage.feed.close()
        await gate.letOneThrough()
        await stage.settle()
        #expect(stage.feed.page == NowPage(status: nil, content: .loading(.workingNow)))
        #expect(stage.look.moment == AgentsDay.at(9, 43) && stage.figures.first == "[not read yet]")
    }

    // MARK: What it publishes

    /// The status, the rows, the lines and the line under them come in one value, and the vitals never bring it again.
    @Test func `a read is published whole and once, and the vitals apart from it`() async throws {
        let stage = try Stage(source: Stage.source(seenBy: .everything))
        await stage.connect(.connected)
        let pages = Pages()
        pages.follow(stage.feed)
        await stage.show()
        for second in 1 ... 5 {
            await stage.provider.record(MeterSample.cpu(0.1 * Double(second), at: AgentsDay.now + Double(second)))
            await stage.turn(at: Double(second))
            #expect(stage.figures.first == "\(second * 10)%")
        }
        #expect(pages.seen == [NowPage(status: nil, content: .loading(.workingNow)), stage.feed.page])
        #expect(stage.feed.published == 1 && stage.feed.reads.started == 1 && stage.feed.vitalsBuilt == 6)
    }

    /// Its own minute, by its clock. Told of new data it goes by that alone, and an old day is worded again as one read
    /// too short a way: its lines are the ones that stood there, and their times move on.
    @Test func `told of new data, what is three minutes old is no longer said of now`() async throws {
        let stage = try Stage(refresh: .whenTold, callLimit: Gate(), source: Stage.source(seenBy: .everything))
        await stage.connect(.connected)
        await stage.show()
        #expect(stage.feed.reads.started == 0, "the first read waits for the call")
        stage.feed.dayHasNewData()
        await stage.settle()
        #expect(stage.feed.page.status == Self.quiet && stage.feed.reads.started == 1)
        let lines = try #require(stage.day().lines)
        await stage.turn(at: 179)
        #expect(stage.feed.page.status == Self.quiet && stage.feed.published == 1)
        await stage.turn(at: 180)
        let day = try stage.day()
        #expect(day.actors.heading == .working && day.notice == NowFeedTests.behind("10:02"))
        #expect(stage.feed.page.status == GlanceStatus(
            sentence: "Sight can't tell right now if all is quiet.", detail: nil
        ))
        #expect(day.lines?.entries == lines.entries && day.lines?.now == AgentsDay.at(10, 5))
        #expect(stage.feed.reads.started == 1 && stage.feed.published == 2)
        stage.feed.dayHasNewData()
        await stage.settle()
        #expect(try stage.day().actors.heading == .workingNow && stage.feed.reads.started == 2)
    }

    /// A row that is another agent's by the next read would be drawn and heard as the one before it.
    @Test func `the feed keeps its rows' numbers from read to read`() async throws {
        let names = ["Claude Code", "OpenClaw"]
        let sessions = try names.map { try AgentsDay.session(named: $0) }
        let (all, fewer) = (AgentsDay.reading(sessions), AgentsDay.reading(Array(sessions.dropFirst())))
        let (sample, gone) = try (Stage.sample(), AgentsDay.now.addingTimeInterval(60))
        let stage = Stage(source: {
            NowFeed.Source(
                AgentsSource(browsers: .sampleDay) { $0 == gone ? fewer : all }, activity: sample.activity,
                sinceLook: sample.sinceLook,
                context: sample.context
            )
        })
        await stage.show()
        let first = try stage.day().actors.rows
        #expect(first.map { AgentsDay.drawn($0.name) } == names)
        await stage.turn(at: 60)
        let second = try stage.day().actors.rows
        #expect(second.map { AgentsDay.drawn($0.name) } == Array(names.dropFirst()))
        #expect(second.map(\.id) == first.dropFirst().map(\.id))
        await stage.turn(at: 120)
        let third = try stage.day().actors.rows
        #expect(third.dropFirst().map(\.id) == second.map(\.id))
        #expect(third.first?.id != first.first?.id, "a number that was given up is not given again")
    }

    /// The source did not answer in time. What was shown goes, and it is no look.
    @Test func `a read that is given up says that the connections could not be read`() async throws {
        let (gate, limit, look) = (Gate(), Gate(), NowLastLook.controlled())
        let stage = try Stage(look: look, limit: limit, source: Stage.source(seenBy: .everything, gate: gate))
        stage.feed.setShown(true)
        await gate.waitForArrivals(1)
        await limit.waitForArrivals(1)
        await limit.letOneThrough()
        await stage.feed.reads.limit?.value
        #expect(stage.feed.page == NowPage(
            status: NowFeedTests.live, content: .unavailable("Sight couldn't read today's connections.")
        ))
        await gate.letOneThrough()
        stage.feed.setShown(false)
        #expect(look.moment == nil)
    }

    // MARK: The hold prompt

    /// The lead's rule: the status never contradicts a prompt on screen, and waits for no read to say so. It is there
    /// before Now shows, so the first frame that is drawn has it and no blocks in its place.
    @Test func `while the hold prompt stands the status says that one thing needs the person`() async throws {
        let gate = Gate()
        let stage = try Stage(source: Stage.source(seenBy: .everything, gate: gate))
        await stage.connect(.connected)
        #expect(!stage.feed.isStatusKnown)
        stage.feed.holdPromptStands(true)
        #expect(stage.feed.page == NowPage(status: Self.held, content: .loading(.workingNow)))
        #expect(stage.feed.isStatusKnown && stage.claims.made.isEmpty && stage.feed.vitalsBuilt == 0)
        stage.feed.holdPromptStands(false)
        #expect(!stage.feed.isStatusKnown, "it is as it was")
        stage.feed.holdPromptStands(true)
        stage.feed.setShown(true)
        await gate.waitForArrivals(1)
        #expect(stage.feed.page.status == Self.held)
        await gate.letOneThrough()
        await stage.settle()
        let counted = GlanceStatus(sentence: "One thing needs you now.", detail: "2 agents are working.")
        #expect(try stage.feed.page.status == counted && stage.rows().count == 3)
        stage.feed.holdPromptStands(false)
        #expect(stage.feed.page.status == Self.quiet)
        stage.feed.holdPromptStands(true)
        #expect(stage.feed.page.status == counted)
    }

    // MARK: The hour erased

    /// The minute of a tile's line is of the hour that was erased, in sight and out of it.
    @Test func `when the hour is erased the tiles go, and in sight they are read again`() async throws {
        let stage = try Stage(source: Stage.source(seenBy: .everything))
        await stage.provider.record(MeterSample.cpu(0.23, at: AgentsDay.now))
        await stage.show()
        #expect(stage.figures.first == "23%")
        _ = await stage.provider.eraseHistory()
        let (taken, turns) = await (stage.turns.taken, stage.feed.turns)
        stage.feed.hourErased()
        #expect(stage.figures.first == "[not read yet]")
        // Without turns of their own the wait below would have no end.
        try #require(stage.feed.turns != turns)
        await stage.turns.waitUntilTaken(taken + 1)
        #expect(stage.feed.vitalsBuilt == 2)

        await stage.provider.record(MeterSample.cpu(0.4, at: AgentsDay.now))
        await stage.turn(at: 1)
        #expect(stage.figures.first == "40%")
        stage.feed.setShown(false)
        let built = stage.feed.vitalsBuilt
        stage.feed.hourErased()
        #expect(stage.figures.first == "[not read yet]" && stage.feed.vitalsBuilt == built)
        #expect(stage.claims.made.last == AttentionBoard.Claim.none)
    }
}
