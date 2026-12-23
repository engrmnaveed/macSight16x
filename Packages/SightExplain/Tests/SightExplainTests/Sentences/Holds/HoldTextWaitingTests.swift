// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// What the hold prompt says of the flows that wait: how many and on which ports, what had left already, the holds that
/// share the prompt, a program that gave up, and how long there is left.
struct HoldTextWaitingTests {
    // MARK: The count

    static func drop(_ ports: [UInt16]) -> [FlowDestination] {
        ports.map { HeldPlaces.host("files.drop.example", port: $0) }
    }

    static let portNotKnown = HeldPlaces.to([("files.drop.example", .flow)], at: nil)

    static func many(
        _ destinations: [FlowDestination],
        _ amount: HoldAmount = HoldTextTests.known
    ) throws -> HoldText {
        var words = try HoldWords(.agent())
        for destination in destinations {
            words.hold(destination, amount)
        }
        return try words.text()
    }

    /// Flows that wait on one hold, the line that counts them, and the ports the details add.
    struct Counted: Sendable, CustomTestStringConvertible {
        let flows: [FlowDestination]
        let line: String?
        let ports: String?

        init(_ flows: [FlowDestination], _ line: String?, ports: String? = nil) {
            self.flows = flows
            self.line = line
            self.ports = ports
        }

        var testDescription: String {
            line ?? "one flow"
        }
    }

    static let counts: [Counted] = [
        Counted(drop([443]), nil),
        Counted(drop([443, 443, 443]), "3 connections are waiting, on port 443."),
        Counted(drop([8443, 443]), "2 connections are waiting, on ports 443 and 8443."),
        Counted(drop([22, 80, 443]), "3 connections are waiting, on ports 22, 80, and 443."),
        Counted(
            drop([22, 80, 443, 8080, 50000]), "5 connections are waiting, on ports 22, 80, 443, and 2 more.",
            ports: "Ports 22, 80, 443, 8080, 50000."
        ),
        Counted([portNotKnown, portNotKnown], "2 connections are waiting."),
        Counted(
            drop([443]) + [portNotKnown], "2 connections are waiting, on ports 443 and others Sight can't tell."
        ),
        Counted(
            drop([22, 80, 443, 8080]) + [portNotKnown],
            "5 connections are waiting, on ports 22, 80, 2 more, and others Sight can't tell.",
            ports: "Ports 22, 80, 443, 8080."
        ),
        // Port 0 is no port.
        Counted(drop([0, 443]), "2 connections are waiting, on ports 443 and others Sight can't tell."),
    ]

    @Test(arguments: counts)
    func `the count line says how many wait and on which ports, and keeps its length`(_ row: Counted) throws {
        let text = try Self.many(row.flows)
        #expect(text.waiting.map(\.text) == [row.line].compactMap(\.self))
        #expect(text.details.ports?.text == row.ports)
        // One address is given, the first flow's, so where several wait it says whose it is.
        let isGiven = row.flows.count > 1 && row.flows.first != Self.portNotKnown
        #expect(text.details.address.lines.first?.note?.text == (isGiven ? "The first connection's." : nil))
    }

    @Test func `flows whose size is not known are said, and so is what had already left`() throws {
        #expect(try Self.many(Self.drop([443, 443]), .atStart).waiting.map(\.text) == [
            "2 connections are waiting, on port 443.", "Sight doesn't know how much all of them would send.",
        ])
        var words = try HoldWords(.agent())
        words.hold(HeldPlaces.drop, .midFlow(alreadySent: 3_400_000, attempted: .known(1_200_000)))
        #expect(try words.text().waiting.map(\.text) == ["3.4 MB had already been sent."])
        words.hold(HeldPlaces.drop, .midFlow(alreadySent: 5000, attempted: .known(5)))
        #expect(try words.text().waiting.map(\.text) == [
            "2 connections are waiting, on port 443.", "3.4 MB had already been sent.",
        ])
    }

    // MARK: Other holds, and none left

    @Test func `other holds that share the prompt are counted, and Keep stopped is said to cover them`() throws {
        let who = try HeldActor.agent()
        guard case let .session(session) = who.actor else { return }
        var words = HoldWords(who)
        words.hold(HeldPlaces.drop)
        let lines = [
            "1 more hold for the same place is waiting. Keep stopped covers it too.",
            "2 more holds for the same place are waiting. Keep stopped covers them too.",
        ]
        for (index, line) in lines.enumerated() {
            let root = HeldActor.root(session.root.agent, pid: 5000 + Int32(index))
            let other = try FlowSession(root: root, kind: .agent, chain: .none, project: session.project)
            words.hold(HeldPlaces.drop, by: .session(other))
            let text = try words.text()
            #expect(text.waiting.map(\.text) == [line])
            // Of the other holds' bytes nothing is known here.
            #expect(text.consequence(.keepStopped) == "Nothing more leaves. Claude Code keeps working.")
        }
    }

    @Test func `a program that gave up is said to have, with no count and no Allow once`() throws {
        var words = try HoldWords(.agent())
        words.hold(HeldPlaces.drop, HoldTextTests.known)
        words.hold(HeldPlaces.drop, HoldTextTests.known)
        words.giveUp()
        let text = try words.text(tool: .named(ObservedString("curl")))
        #expect(text.waiting.map(\.text) == [
            "curl gave up waiting. Your answer still counts if it tries again.",
            // What was tried is still said, of the flow that stands for them all.
            "Together these connections tried to send at least 1.2 MB.",
        ])
        #expect(text.choices.map(\.choice) == [.keepStopped, .allowForSession])
        #expect(text.limit == nil)
        #expect(text.sentence.text == "Claude Code tried to send data to an address Sight doesn't recognize.")
        #expect(
            try words.text().waiting.first?.text
                == "Claude Code gave up waiting. Your answer still counts if it tries again."
        )
    }

    // MARK: The countdown

    static func countdown(_ prompt: HoldPrompt, at steady: Int64) -> String {
        Sentence.holdCountdown(prompt, at: steady, formatter: Formats.formatter).text
    }

    @Test func `the countdown says what the hold becomes, and never less than nothing`() throws {
        var stops = try HoldWords(.agent())
        stops.hold(HeldPlaces.drop)
        let prompt = try #require(stops.queue.prompt)
        #expect(prompt.onTimeout == .stop)
        #expect(Self.countdown(prompt, at: prompt.deadline - 30_000_000) == "Stops by itself in 0:30")
        #expect(Self.countdown(prompt, at: prompt.deadline - 1) == "Stops by itself in 0:01")
        for steady in [prompt.deadline, prompt.deadline + 5_000_000, .max] {
            #expect(Self.countdown(prompt, at: steady) == "Stops by itself in 0:00")
        }
        var passes = try HoldWords(.app())
        passes.hold(HeldPlaces.drop, reason: .rule)
        let other = try #require(passes.queue.prompt)
        #expect(other.onTimeout == .pass)
        #expect(Self.countdown(other, at: other.deadline - 24_000_000) == "Goes through by itself in 0:24")
    }
}
