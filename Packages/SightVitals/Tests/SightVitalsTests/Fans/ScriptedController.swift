// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightVitals
import Synchronization

/// A made-up System Management Controller, which notes everything that is asked of it: the class of the driver opened,
/// and every block sent, taken apart byte by byte here and not with the code under test.
final class ScriptedController: Sendable {
    /// What a key says.
    enum Value {
        case byte(UInt8)
        case float(Float)
        /// A value under another type, or of another size, than the project knows.
        case odd(type: String, bytes: [UInt8])
        /// The driver takes no question about the key.
        case refused(Int32)
        /// The answer is not of the size it should be.
        case cutShort
    }

    /// A block as the driver would read it. `rest` is every byte that has no meaning the project knows.
    struct Sent: Hashable {
        let command: UInt8
        let key: String
        let size: UInt32
        let rest: Set<UInt8>
    }

    struct Asked {
        var classes: [String] = []
        var blocks: [Sent] = []

        /// The names of the keys asked for, by the command.
        func keys(_ command: UInt8) -> [String] {
            blocks.filter { $0.command == command }.map(\.key)
        }
    }

    private struct State {
        var keys: [String: Value]
        /// Why the driver cannot be opened, or refuses every call, or `nil` when it does neither.
        var opening: SMCFailure?
        var calls: SMCFailure?
        var asked = Asked()
        var next: (keys: [String: Value], blocks: Int)?
        /// How many connections are open.
        var held = 0
    }

    /// Goes with a connection, and is gone when nothing can be sent on it any more.
    private final class Lease: Sendable {
        let controller: ScriptedController

        init(of controller: ScriptedController) {
            self.controller = controller
            controller.state.withLock { $0.held += 1 }
        }

        deinit {
            controller.state.withLock { $0.held -= 1 }
        }
    }

    private let state: Mutex<State>

    /// Has these keys and no other.
    init(_ keys: [String: Value]) {
        state = Mutex(State(keys: keys))
    }

    /// Everything asked for so far.
    var asked: Asked {
        state.withLock { $0.asked }
    }

    /// Returns once this many connections are open, or when the test is cancelled because its time is up. A call can
    /// hold its connection for a moment after it has answered.
    func untilOpen(_ connections: Int) async {
        while !Task.isCancelled, state.withLock({ $0.held }) != connections {
            await Task.yield()
        }
    }

    /// Makes a key say something else, or takes it away.
    func set(_ key: String, to value: Value?) {
        state.withLock { $0.keys[key] = value }
    }

    /// Has these keys and no other from now on.
    func replace(with keys: [String: Value]) {
        state.withLock { $0.keys = keys }
    }

    /// Has these keys and no other once it has been sent this many blocks in all.
    func replace(with keys: [String: Value], afterBlocks blocks: Int) {
        state.withLock { $0.next = (keys, blocks) }
    }

    /// Refuses to be opened from now on, or every call on an open connection, or neither.
    func refuse(opening: SMCFailure? = nil, calls: SMCFailure? = nil) {
        state.withLock { state in
            state.opening = opening
            state.calls = calls
        }
    }

    /// The controller as a source sees it.
    var open: SMCConnection.Opener {
        { [self] className throws(SMCFailure) in
            let refusal = state.withLock { state in
                state.asked.classes.append(className)
                return state.opening
            }
            if let refusal {
                throw refusal
            }
            let lease = Lease(of: self)
            return { block throws(SMCFailure) in try lease.controller.answer(block.bytes) }
        }
    }

    private func answer(_ block: [UInt8]) throws(SMCFailure) -> [UInt8] {
        let sent = Self.taken(block)
        let (value, refusal) = state.withLock { state in
            if let (keys, blocks) = state.next, state.asked.blocks.count >= blocks {
                state.keys = keys
                state.next = nil
            }
            state.asked.blocks.append(sent)
            return (state.keys[sent.key], state.calls)
        }
        if let refusal {
            throw refusal
        }
        var answer = [UInt8](repeating: 0, count: 80)
        let (type, bytes): (String, [UInt8])
        switch value {
        case nil:
            // What the driver says of a key it does not have.
            answer[40] = 132
            return answer
        case let .refused(status): throw .refused(status)
        case .cutShort: return [UInt8](repeating: 0, count: 40)
        case let .byte(number): (type, bytes) = ("ui8 ", [number])
        case let .float(number): (type, bytes) = ("flt ", withUnsafeBytes(of: number.bitPattern) { Array($0) })
        case let .odd(oddType, oddBytes): (type, bytes) = (oddType, oddBytes)
        }
        if sent.command == 9 {
            answer[28] = UInt8(bytes.count)
            answer.replaceSubrange(32 ..< 36, with: type.utf8.reversed())
        } else if sent.size == bytes.count {
            answer.replaceSubrange(48 ..< 48 + bytes.count, with: bytes)
        } else {
            answer[40] = 135
        }
        return answer
    }

    private static func taken(_ block: [UInt8]) -> Sent {
        guard block.count == 80 else { return Sent(command: 0, key: "", size: 0, rest: Set(block)) }
        let known = [0, 1, 2, 3, 28, 29, 30, 31, 42]
        return Sent(
            command: block[42],
            key: String(bytes: block[0 ..< 4].reversed(), encoding: .utf8) ?? "",
            size: UInt32(block[28]) + UInt32(block[29]) << 8 + UInt32(block[30]) << 16 + UInt32(block[31]) << 24,
            rest: Set(block.enumerated().filter { !known.contains($0.offset) }.map(\.element))
        )
    }
}

/// Made-up fans in the shape spike S2 recorded: which keys, and how each is laid out. No value comes from a real Mac.
enum FanFixtures {
    typealias Keys = [String: ScriptedController.Value]

    /// Two fans, both turning.
    static let turning: Keys = [
        "FNum": .byte(2),
        "F0Ac": .float(2400), "F0Mn": .float(2200), "F0Mx": .float(7500),
        "F1Ac": .float(2600.5), "F1Mn": .float(2300), "F1Mx": .float(8000),
    ]

    /// The same two, both stopped.
    static let stopped = turning.merging(["F0Ac": .float(0), "F1Ac": .float(0)]) { $1 }

    /// A Mac with no fan.
    static let none: Keys = ["FNum": .byte(0)]

    /// The keys beside the fans' that a controller has and nothing may ask for.
    static let others: Keys = ["F0Tg": .float(2400), "F0Md": .byte(0), "TC0P": .float(50), "PSTR": .float(10)]

    /// Every way a key can answer that gives no figure: missing, zero, too low, too high, no number, of another type or
    /// size, an answer cut short, and a call refused.
    static let odd: [ScriptedController.Value?] = [
        nil, .float(0), .float(-1), .float(10000.5), .float(.nan), .byte(1), .odd(type: "fpe2", bytes: [36, 192]),
        .odd(type: "ui32", bytes: [0, 0, 9, 96]), .odd(type: "flt ", bytes: [0, 0]), .cutShort, .refused(-536_870_206),
    ]

    /// Speeds a fan has while it starts, stops or runs away: figures, but unusual ones.
    static let unusual: [ScriptedController.Value?] = [1, 500, 999, 1200, 2199, 7501, 10000].map { .float($0) }

    /// Every kind of state a source can meet: each number of fans that can and cannot be, and for two fans, each key of
    /// the first in every odd and unusual state, with the second well and with the second the same. A source may ask
    /// for something only because something else is missing, odd or slow, so a test that notes what is asked for goes
    /// through all of these.
    static let everyState: [Keys] = {
        let counts: [ScriptedController.Value?] = [0, 1, 2, 3, 10, 11, 255].map { .byte($0) } + odd
        var states = [none, [:]] + counts.map { value in
            var state = turning
            state["FNum"] = value
            return state
        }
        for value in odd + unusual {
            for keys in [["F0Ac"], ["F0Mn"], ["F0Mx"], ["F0Ac", "F1Ac"], ["F0Mn", "F0Mx", "F1Mn", "F1Mx"]] {
                var state = turning
                for key in keys {
                    state[key] = value
                }
                states.append(state)
            }
        }
        return states.map { $0.merging(others) { own, _ in own } }
    }()
}
