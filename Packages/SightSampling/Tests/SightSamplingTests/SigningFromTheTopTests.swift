// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
@testable import SightSampling
import Testing

/// The order signatures are told in: never that of a process while one above it is still to be read (M2-29, N4). An
/// agent known before the one that started it would begin a session of its own.
struct SigningFromTheTopTests {
    /// Who holds a socket, by their place in the family: nobody, the lowest ones, one in the middle, all of them.
    static let holders: [Set<Int>] = [[], [4], [5], [3, 5], [2, 4], [0, 1, 2, 3, 4, 5]]

    /// Looks until the first pass is over, and gives each signature told while one above was still to be read.
    static func toldTooEarly(_ mac: inout FamilyMac) -> [String] {
        var found: [String] = []
        while mac.reader.firstPassEnded == nil, mac.looks < 40 {
            for event in mac.look() {
                guard case let .changed(process) = event, process.signing.isKnown else { continue }
                let waiting = mac.untoldAbove(process.key)
                if !waiting.isEmpty {
                    found.append("\(process.key.pid) before \(waiting.map(\.pid)) at look \(mac.looks)")
                }
            }
        }
        return found
    }

    @Test(arguments: [Family.line, .branches], holders)
    func `whatever the order they are listed in, one above is told of first`(family: Family, holders: Set<Int>) {
        var wrong: [String] = []
        var unfinished = 0
        for order in Family.orders(of: family.members.count) {
            var mac = FamilyMac(family, listed: order, holders: holders)
            let early = Self.toldTooEarly(&mac)
            wrong += early.prefix(1).map { "\(order): \($0)" }
            unfinished += mac.reader.firstPassEnded == nil ? 1 : 0
        }
        #expect(wrong.isEmpty, "\(wrong.count) of 720 orders, the first: \(wrong.first ?? "")")
        #expect(unfinished == 0)
    }

    /// With the shares kept for the holders of sockets and those above them, and with the core's own budget.
    @Test(arguments: [
        SigningBudget(rest: 1, holders: 1, total: 1), SigningBudget(rest: 1, holders: 1, ancestors: 1, total: 1),
        SigningBudget(rest: 1, holders: 1, total: 2), SigningBudget(rest: 1, holders: 2, ancestors: 1, total: 3), nil,
    ])
    func `whatever share of the budget is kept for whom, one above is told of first`(budget: SigningBudget?) {
        var wrong: [String] = []
        for holders in Self.holders {
            for focus in [[], [2], [4]] as [Set<Int>] {
                var mac = FamilyMac(.line, listed: [5, 4, 3, 2, 1, 0], holders: holders, budget: budget)
                let keys = mac.family.keys
                mac.driver.core.setProcessAttention(
                    Attention(isWatched: true, focus: Set(focus.map { keys[$0] })), at: .zero
                )
                let early = Self.toldTooEarly(&mac)
                if !early.isEmpty || mac.reader.firstPassEnded == nil {
                    wrong.append("holders \(holders.sorted()), focus \(focus.sorted()): \(early)")
                }
            }
        }
        #expect(wrong.isEmpty, "\(wrong.count) of 18, the first: \(wrong.first ?? "")")
    }

    /// An agent and its child that start between two looks, once the first pass is over, are the same case.
    @Test func `it holds for those that start later too`() {
        var mac = FamilyMac(.line)
        let started = mac.processes.dropFirst(2)
        mac.processes = Array(mac.processes.prefix(2))
        #expect(Self.toldTooEarly(&mac).isEmpty)
        #expect(mac.reader.firstPassEnded != nil)
        mac.processes = started.reversed() + mac.processes
        mac.holders = [mac.family.keys[4]]
        var told: [Int32] = []
        while told.count < 4, mac.looks < 40 {
            for event in mac.look() {
                guard case let .changed(process) = event, process.signing.isKnown else { continue }
                told.append(process.key.pid)
                #expect(mac.untoldAbove(process.key).isEmpty)
            }
        }
        #expect(told.sorted() == [102, 103, 104, 105])
    }

    /// The shell between exits before anything is read: the stream still says who started whom.
    @Test func `one above an exited one is still above`() {
        var mac = FamilyMac(.line, listed: [5, 4, 3, 2, 1, 0], holders: [4])
        mac.look()
        let shell = mac.family.keys[3]
        mac.processes.removeAll { $0.key == shell }
        // As the system does: the agent below it is given to `launchd`.
        mac.processes = mac.processes.map { facts in
            guard facts.parent == .known(shell) else { return facts }
            var orphan = facts
            orphan.parent = .known(Fixture.launchd)
            return orphan
        }
        #expect(Self.toldTooEarly(&mac).isEmpty)
        #expect(mac.reader.firstPassEnded != nil)
    }

    /// What is above and cannot be read holds nobody back.
    @Test func `one above whose check fails, or whose path is not known, is waited for no longer`() {
        for unknownPath in [false, true] {
            var mac = FamilyMac(.line, holders: [4])
            if unknownPath {
                mac.processes[2].executablePath = .unknown(.notReported)
            } else {
                mac.failing[mac.family.keys[2]] = .max
            }
            while mac.reader.firstPassEnded == nil, mac.looks < 40 {
                mac.look()
            }
            #expect(mac.reader.firstPassEnded != nil)
            #expect(mac.driver.core.state.runningProcesses.count { $0.signing.isKnown } == 5)
        }
    }
}
