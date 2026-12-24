// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
@testable import SightExplain
import SightNet
import Testing

/// Safari, the sample day's one browser (decision 98): where it connected is not kept, so its inputs hold its
/// connections, their times and their bytes, and nothing of the far end, while demo mode's provider reports the far end
/// as a live one does.
struct DemoActivityNotKeptTests {
    /// Each change of Safari's connections, with the input made of it.
    static func safari() throws -> [(change: Timed<ConnectionEvent>, record: ConnectionActivity)] {
        try Activity.pairs(Activity.make()).filter {
            try Activity.actor(of: $0.change).name.untrusted == "Safari"
        }
    }

    @Test func `the one browser is Safari, an app with no session`() {
        let browsers = SampleDay.actorRows.filter(\.isBrowser)
        #expect(browsers.map(\.name) == ["Safari"])
        #expect(browsers.map(\.kind) == [.app])
    }

    /// The rule on rows the sample day does not have: a browser that an agent or a bot is keeps where it connected.
    @Test(arguments: DemoActor.Kind.allCases)
    func `a browser's destinations are kept only when it is an agent or a bot`(_ kind: DemoActor.Kind) {
        let browser = ActorRow(name: "A", kind: kind, activity: .notTracked, processes: [], isBrowser: true)
        #expect(browser.keepsDestinations == [.agent, .bot].contains(kind))
        let other = ActorRow(name: "A", kind: kind, activity: .notTracked, processes: [])
        #expect(other.keepsDestinations)
    }

    @Test func `each process keeps its destinations as its actor's row says`() {
        for row in SampleDay.actorRows {
            for process in row.processes {
                #expect(SampleDay.keepsDestinations(of: process) == (row.name != "Safari"), "\(row.name)")
            }
        }
    }

    @Test func `the browser's connections keep their times and their bytes, and nothing of where they went`() throws {
        let pairs = try Self.safari()
        #expect(Set(pairs.map(\.record.id)).count == 8)
        for (change, record) in pairs {
            let observed = try #require(change.event.record)
            #expect(record.destination == .ofBrowser)
            #expect(record.remote == .unknown(.notReported))
            #expect(record.firstContact.forActor == .unknown(.notReported))
            #expect(record.firstContact.forMac == .unknown(.notReported))
            #expect(record.firstSeen == observed.firstSeen)
            #expect(record.lastSeen == observed.lastSeen)
            #expect(record.end == observed.end)
            #expect(record.bytes == observed.bytes)
            #expect(record.direction == observed.direction)
            #expect(record.verdict == .pass && record.reason == .noScope)
        }
    }

    @Test func `the provider still reports the far end, as a live one does`() throws {
        var hosts: Set<String> = []
        for (change, _) in try Self.safari() {
            let observed = try #require(change.event.record)
            #expect(observed.remote.isKnown)
            guard case let .known(host) = observed.hostName else {
                Issue.record("a connection of Safari's has no host in the stream")
                continue
            }
            hosts.insert(host.name.untrusted)
        }
        #expect(hosts == Set(SampleDay.sampleHosts.prefix(8)))
    }

    @Test func `every other actor's destinations are kept, to the same hosts too`() throws {
        var kept: Set<String> = []
        for (change, record) in try Activity.pairs(Activity.make()) {
            let actor = try Activity.actor(of: change).name.untrusted
            guard actor != "Safari" else { continue }
            #expect(record.destination.naming != .notKept, "\(actor)")
            #expect(record.remote.isKnown, "\(actor)")
            if case let .host(bound) = record.destination.naming {
                kept.insert(bound.host.untrusted)
            }
        }
        #expect(kept.isSuperset(of: SampleDay.sampleHosts))
    }

    /// The scenario has one destination that stands for what is not kept, as the store has one row for it, and it is
    /// Safari's alone.
    @Test func `one destination stands for all that is not kept, and only Safari's connections name it`() throws {
        let scenario = Day.scenario
        let standing = scenario.destinations.filter { $0.category == .notKept }
        #expect(standing.count == 1)
        #expect(standing.first?.service == nil)
        #expect(standing.first?.isNewToday == false)
        let named = scenario.connections.filter { scenario.destination(of: $0.id)?.category == .notKept }
        #expect(try Set(named.map(\.id)) == Set(Self.safari().map(\.record.id)))
    }

    /// Activity never names a browser's destination (decision 98, point 5), at any depth.
    @Test(arguments: Depth.allCases)
    func `no line of Safari's names a host or an address`(_ depth: Depth) throws {
        let bursts = try BurstGrouper.group(Activity.make().inputs(through: Day.now))
            .filter { $0.subject.name == .observed(ObservedString("Safari")) }
        #expect(bursts.count == 8)
        let lines = ConnectionTimeline.lines(
            of: bursts,
            at: DemoActivity.watermark(at: Day.now),
            depth: depth,
            context: Activity.context,
            verb: .talking
        )
        let expected = depth == .detail ? "Received data" : "Safari received 11 MB."
        #expect(lines.map(\.sentence.text) == Array(repeating: expected, count: 8))
    }

    @Test func `its row reads Not kept, with its amounts and no host or port`() throws {
        let bursts = try BurstGrouper.group(Activity.make().inputs(through: Day.now))
        let burst = try #require(bursts.first { $0.subject.name == .observed(ObservedString("Safari")) })
        let row = try #require(ConnectionRow(burst, session: nil, context: Activity.context))
        #expect(row.destination.title.text == "Not kept")
        #expect(row.destination.detail == nil)
        #expect(row.sent.text == "250 KB" && row.received.text == "11 MB")
        #expect(row.verdict.text == "Allowed")
        #expect(row.detail.host == nil && row.detail.port == nil)
        #expect(row.detail.firstSeen.text == "Not kept")
    }

    /// While a connection of Safari's is open, its line says no more of where it went than the ended one's.
    @Test func `an open connection of Safari's names no place either`() throws {
        let open = Day.at(9, 30, 1)
        let bursts = try BurstGrouper.group(Activity.make().inputs(through: open))
            .filter { $0.subject.name == .observed(ObservedString("Safari")) && $0.openConnections > 0 }
        let burst = try #require(bursts.first)
        let line = Sentence.connection(
            burst,
            at: DemoActivity.watermark(at: open),
            depth: .glance,
            context: Activity.context
        )
        #expect(line?.text == "Safari is talking to an address.")
    }
}
