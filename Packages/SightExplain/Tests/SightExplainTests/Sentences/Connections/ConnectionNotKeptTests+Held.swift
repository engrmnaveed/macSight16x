// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// Held and stopped lines whose destination is not kept. Several connections of one actor share a line, and nothing
/// says that they went to one place, so no line says they did: not a count of them, and not an amount, which is what
/// they all tried to send together.
extension ConnectionNotKeptTests {
    /// How many connections a line has, and how a sentence counts them.
    static let counts: [(Int, String)] = [
        (1, "a connection"), (2, "2 connections"), (3, "3 connections"), (1200, "1,200 connections"),
    ]

    @Test(arguments: counts)
    func `a stopped line counts its connections and names no place`(_ connections: Int, _ counted: String) throws {
        for reason in [ReasonCode.never, nil] {
            let burst = try Self.burst(
                .stopped(reason: reason), connections: connections, notOutbound: connections
            )
            #expect(Words.text(burst) == "Stopped: Safari had \(counted).")
            #expect(Words.text(burst, .detail) == "Had \(counted)")
            #expect(Words.text(burst, .inspect) == "Stopped: Safari had \(counted).")
        }
    }

    /// "It's outside its scope." after a count would have nothing to be about, so the scope is said of the connections.
    @Test(arguments: counts)
    func `a line stopped in Lockdown says its connections were outside the scope`(
        _ connections: Int, _ counted: String
    ) throws {
        let burst = try Self.burst(.stopped(reason: .lockdown), connections: connections, notOutbound: 1)
        #expect(Words.text(burst) == "Stopped: Safari had \(counted) outside its scope.")
        #expect(Words.text(burst, .detail) == "Had \(counted) outside its scope")
        #expect(Words.text(burst, .inspect) == "Stopped: Safari had \(counted) outside its scope.")
    }

    @Test(arguments: counts)
    func `a held line counts its connections and says what they tried to send, and no place`(
        _ connections: Int, _ counted: String
    ) throws {
        let burst = try Self.burst(
            Bursts.hold(.keptStoppedByYou), connections: connections, notOutbound: connections
        )
        let object = connections == 1 ? "it" : "them"
        #expect(
            Words.text(burst)
                == "Stopped: Safari had \(counted) and tried to send 1.2 MB. You kept \(object) stopped."
        )
        #expect(Words.text(burst, .detail) == "Tried to send 1.2 MB, kept stopped by you")
        let held = connections == 1 ? "the connection" : counted
        #expect(
            Words.text(burst, .inspect)
                == "Safari had \(counted) and tried to send 1.2 MB. Sight held \(held) and you kept \(object) stopped."
        )
    }

    /// Seen to be opened on this Mac, the line may say who tried. "Tried to send 1.2 MB to an address" would say that
    /// all of it was for one place.
    @Test(arguments: counts)
    func `an outbound held line says the amount alone, whatever its count`(_ connections: Int, _: String) throws {
        let burst = try Self.burst(Bursts.hold(.waiting), connections: connections, open: connections)
        #expect(Words.text(burst) == "Held: Safari tried to send 1.2 MB. Waiting for you.")
        let unknown = try Self.burst(
            Bursts.hold(.waiting, attempted: .unknown(.notReported)), connections: connections, open: connections
        )
        #expect(Words.text(unknown) == "Held: Safari tried to send data. Waiting for you.")
    }

    /// It tried to reach an address, one or several: the words claim no more, and say nothing of an amount.
    @Test(arguments: counts)
    func `an outbound stopped line says that an address was tried`(_ connections: Int, _: String) throws {
        let burst = try Self.burst(.stopped(reason: .lockdown), connections: connections)
        #expect(Words.text(burst) == "Stopped: Safari tried to reach an address. It's outside its scope.")
        #expect(Words.text(burst, .detail) == "Tried to reach an address outside its scope")
    }

    /// The answer that adds where a connection went to a scope has nothing before it to call "it".
    @Test func `an answer that added the destination to a scope names what was added`() throws {
        for (connections, notOutbound) in [(1, 0), (1, 1), (3, 0), (3, 3)] {
            let burst = try Self.burst(
                Bursts.hold(.addedToScope), connections: connections, notOutbound: notOutbound
            )
            let glance = try #require(Words.text(burst))
            #expect(glance.hasSuffix(" tried to send 1.2 MB. You added the destination to Safari's scope."))
            let inspect = try #require(Words.text(burst, .inspect))
            let held = connections == 1 ? "the connection" : "3 connections"
            #expect(inspect.hasSuffix(" Sight held \(held). You added the destination to Safari's scope."))
        }
    }

    /// A count that is not whole is said as it is anywhere: at least so many, or one and no more.
    @Test func `a count that a gap or a limit left short is said so`() throws {
        let gap = try Self.burst(
            Bursts.hold(.waiting, gapInside: true), connections: 3, open: 3, notOutbound: 3
        )
        #expect(
            Words.text(gap)
                == "Held: Safari had at least 3 connections and tried to send data. Waiting for you."
        )
        let untracked = try Bursts.make(
            subject: Subjects.observed("Safari"),
            destination: .notKept,
            line: .stopped(reason: .never),
            connections: 3,
            untracked: 1,
            bytes: .unknown(.notReported),
            firstContact: .unknown(.notReported),
            notOutbound: 3
        )
        #expect(Words.text(untracked) == "Stopped: Safari had a connection.")
    }

    /// Every held and stopped form at every depth, in both families: none says the connections had a place in common.
    @Test func `no held or stopped line of several connections says they share a place`() throws {
        let holds = HoldFacts.Outcome.allCases.map { Bursts.hold($0) }
        let stops = [ReasonCode.lockdown, .never, nil].map { Burst.Line.stopped(reason: $0) }
        for line in holds + stops {
            for connections in [2, 3, 1200] {
                for notOutbound in [0, 1, connections] {
                    let burst = try Self.burst(line, connections: connections, notOutbound: notOutbound)
                    for depth in Depth.allCases {
                        let text = try #require(Words.text(burst, depth, at: Self.watermark))
                        #expect(!text.contains("with an address"), "\(depth): \(text)")
                        #expect(!text.contains("to an address"), "\(depth): \(text)")
                    }
                }
            }
        }
    }

    /// The review's input, through the grouper: three connections whose direction is inbound, each stopped.
    @Test func `three inbound connections stopped are one line that says three and no place`() throws {
        let safari = try Subjects.observed("Safari")
        let bursts = try BurstGrouper.group((0 ..< 3).map { position in
            try .connection(Flow.record(
                subject: safari, destination: .notKept, firstSeen: Double(position), end: Double(position) + 1,
                verdict: .stop, reason: .never, direction: .known(.inbound)
            ))
        } + [Marks.watermark(500)])
        #expect(bursts.count == 1)
        #expect(try Words.text(#require(bursts.first)) == "Stopped: Safari had 3 connections.")
    }
}
