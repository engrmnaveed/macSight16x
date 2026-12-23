// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// The amounts on the hold prompt: a sum of all that wait, "at least" where some of it may be missing, and one
/// connection's said to be one connection's. So an upload split over many connections reads as large as it is.
struct HoldTextAmountTests {
    /// What happens on a hold, in order.
    enum Step: Sendable {
        case hold(HoldAmount)
        /// The same place, held for another session of the agent, on a hold of its own.
        case holdForAnotherSession(HoldAmount)
        /// The flow that came as this one closes.
        case close(Int)
    }

    static func sends(_ bytes: UInt64, after sent: UInt64 = 0) -> Step {
        .hold(.midFlow(alreadySent: sent, attempted: .known(bytes)))
    }

    static func words(_ steps: [Step]) throws -> HoldWords {
        let who = try HeldActor.agent()
        var words = HoldWords(who)
        for step in steps {
            switch step {
            case let .hold(amount): words.hold(HeldPlaces.drop, amount)
            case let .close(index): words.close(index)
            case let .holdForAnotherSession(amount):
                guard case let .session(session) = who.actor else { continue }
                let root = HeldActor.root(session.root.agent, pid: 5000)
                let other = try FlowSession(root: root, kind: .agent, chain: .none, project: session.project)
                words.hold(HeldPlaces.drop, amount, by: .session(other))
            }
        }
        return words
    }

    // MARK: What was tried

    static let megabyte: UInt64 = 1_200_000

    /// Some steps, and what the prompt says of the bytes the flows tried to send.
    struct Tried: Sendable, CustomTestStringConvertible {
        let steps: [Step]
        /// What the sentence says the actor tried to do.
        let sentence: String
        /// What the line under the answers gives where some may be missing.
        let atLeast: String?

        init(_ steps: [Step], _ sentence: String, atLeast: String? = nil) {
            self.steps = steps
            self.sentence = sentence
            self.atLeast = atLeast
        }

        var testDescription: String {
            "\(steps.count) steps: \(sentence), at least \(atLeast ?? "nothing")"
        }
    }

    static let tried: [Tried] = [
        Tried([sends(megabyte)], "send 1.2 MB to"),
        Tried([sends(megabyte), sends(megabyte)], "send 2.4 MB to"),
        Tried(Array(repeating: sends(megabyte), count: 32), "send 38 MB to"),
        // One more waits on another hold that shares the prompt.
        Tried(Array(repeating: sends(megabyte), count: 33), "send data to", atLeast: "38 MB"),
        Tried([sends(megabyte), .holdForAnotherSession(.atStart)], "send data to", atLeast: "1.2 MB"),
        // What one of them would send is not known.
        Tried([sends(megabyte), .hold(.atStart)], "send data to", atLeast: "1.2 MB"),
        Tried([.hold(.atStart), sends(megabyte)], "reach", atLeast: "1.2 MB"),
        Tried([.hold(.atStart), .hold(.atStart)], "reach"),
        // One closed, and what it tried to send is not in the sum.
        Tried([sends(50_000_000), sends(megabyte), .close(0)], "send data to", atLeast: "1.2 MB"),
        Tried([sends(megabyte), sends(50_000_000), .close(1)], "send data to", atLeast: "1.2 MB"),
        Tried([.hold(.atStart), sends(megabyte), .close(0)], "reach", atLeast: "1.2 MB"),
        // Every one closed: the first stands for them, and is the whole only where it was alone.
        Tried([sends(megabyte), .close(0)], "send 1.2 MB to"),
        Tried([sends(megabyte), sends(megabyte), .close(0), .close(1)], "send data to", atLeast: "1.2 MB"),
        Tried([sends(megabyte), .close(0), .hold(.atStart)], "send data to", atLeast: "1.2 MB"),
        // Nothing is no amount.
        Tried([sends(0), sends(0)], "send data to"),
        Tried([sends(0), sends(megabyte)], "send 1.2 MB to"),
    ]

    @Test(arguments: tried)
    func `the sentence gives the sum where it is one, and else a line gives at least what is known`(
        _ row: Tried
    ) throws {
        let text = try Self.words(row.steps).text()
        #expect(text.sentence.text == "Claude Code tried to \(row.sentence) an address Sight doesn't recognize.")
        let lines = text.waiting.map(\.text).filter { $0.contains("tried to send") }
        let line = row.atLeast.map { "Together these connections tried to send at least \($0)." }
        #expect(lines == [line].compactMap(\.self))
        // Never both: what is known of the amounts, and that nothing is.
        let isUnknown = text.waiting.contains { $0.text == "Sight doesn't know how much all of them would send." }
        #expect(!isUnknown || line == nil)
    }

    // MARK: What had left already

    static let sent: [(steps: [Step], line: String?)] = [
        ([sends(5)], nil),
        ([sends(5, after: 5000)], "5.0 KB had already been sent."),
        ([sends(5, after: 3_400_000), sends(5, after: 3_400_000)], "6.8 MB had already been sent."),
        // A flow that closed had sent it all the same.
        ([sends(5, after: 5000), sends(5, after: 50_000_000), .close(1)], "50 MB had already been sent."),
        ([sends(5, after: 50_000_000), .close(0)], "50 MB had already been sent."),
        // Of the hold that shares the prompt nothing is known here.
        (
            [sends(5, after: 3_400_000), .holdForAnotherSession(.midFlow(alreadySent: 9, attempted: .known(5)))],
            "At least 3.4 MB had already been sent."
        ),
    ]

    @Test(arguments: sent.indices)
    func `what had already left is the sum of every flow that joined`(_ index: Int) throws {
        let (steps, line) = Self.sent[index]
        let lines = try Self.words(steps).text().waiting.map(\.text)
        #expect(lines.filter { $0.contains("already been sent") } == [line].compactMap(\.self))
    }

    // MARK: Whose the reasons are

    @Test func `an upload among the reasons is said to be the first connection's once there are more`() throws {
        let upload = try DecisionSignal(.upload(Self.megabyte, .moreThanKnownUsual, .new), points: 3)
        let line = "The reasons are the first connection's."
        let count = "2 connections are waiting, on port 443."
        let alone = try Self.words([Self.sends(Self.megabyte)])
        #expect(try alone.text(signals: [upload]).waiting.isEmpty)

        let two = try Self.words([Self.sends(Self.megabyte), Self.sends(Self.megabyte)])
        #expect(try two.text(signals: [upload]).waiting.map(\.text) == [count, line])
        // The first may have gone.
        let left = try Self.words([Self.sends(Self.megabyte), Self.sends(Self.megabyte), .close(0)])
        #expect(try left.text(signals: [upload]).waiting.last?.text == line)
        // No other reason gives an amount.
        #expect(try two.text(signals: [DecisionSignal(.away, points: 1)]).waiting.map(\.text) == [count])
    }

    // MARK: In any stream

    /// What the prompt said of the amounts of one random hold, against a list of its flows kept here.
    private struct Ledger {
        var open: [Int] = []
        var tried: [UInt64?] = []
        var sent: UInt64 = 0

        var known: UInt64 {
            tried.compactMap(\.self).reduce(0, +)
        }

        /// Does one thing at random, here and on the hold.
        mutating func step(_ words: inout HoldWords, _ random: inout SplitMix) {
            if Int.random(in: 0 ..< 4, using: &random) == 0, let index = open.randomElement(using: &random) {
                words.close(index)
                open.removeAll { $0 == index }
                return
            }
            let isKnown = Int.random(in: 0 ..< 5, using: &random) > 0
            let bytes: UInt64? = isKnown ? UInt64.random(in: 1 ... 9, using: &random) : nil
            let left = UInt64.random(in: 0 ... 3, using: &random)
            let attempted = bytes.map(Observed.known) ?? .unknown(.notReported)
            words.hold(HeldPlaces.drop, .midFlow(alreadySent: left, attempted: attempted))
            open.append(tried.count)
            tried.append(bytes)
            sent += left
        }
    }

    /// An amount with no "at least" is all that the hold's flows tried to send, and one with it is never more.
    @Test func `no amount is said to be the whole where it is not`() throws {
        var random = SplitMix(seed: 41)
        var whole = 0
        var short = 0
        for _ in 0 ..< 150 {
            var words = try HoldWords(.agent())
            var ledger = Ledger()
            for _ in 0 ..< 8 {
                ledger.step(&words, &random)
                let text = try words.text()
                if let said = Self.bytes(in: text.sentence.text, after: "send ") {
                    whole += 1
                    #expect(said == ledger.known)
                    #expect(!ledger.tried.contains(nil))
                }
                let lines = text.waiting.map(\.text)
                if let line = lines.first(where: { $0.hasPrefix("Together ") }) {
                    short += 1
                    #expect(try #require(Self.bytes(in: line, after: "at least ")) <= ledger.known)
                }
                let left = lines.first { $0.hasSuffix("already been sent.") }
                #expect((left.flatMap { Self.bytes(in: $0, after: "") } ?? 0) == ledger.sent)
            }
        }
        #expect(whole > 200, "\(whole)")
        #expect(short > 200, "\(short)")
    }

    /// The bytes a line gives: "12 bytes", or `nil`.
    private static func bytes(in line: String, after words: String) -> UInt64? {
        let start = words.isEmpty ? line.startIndex : line.range(of: words)?.upperBound
        return start.flatMap { UInt64(line[$0...].prefix(while: \.isNumber)) }
    }
}
