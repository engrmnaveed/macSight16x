// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightSampling
import Testing

/// When every program that ran at the first look has been asked who signed it, on made-up lists: which look finds it
/// so, never how long that takes on a real Mac.
struct FirstPassTests {
    /// So many processes at the first look, watched or in the background, and the look that ends the pass.
    struct Row: CustomTestStringConvertible {
        var processes: Int
        var isWatched: Bool
        var look: Int

        var testDescription: String {
            "\(processes) processes, \(isWatched ? "watched" : "in the background")"
        }
    }

    @Test(arguments: [
        Row(processes: 0, isWatched: true, look: 1), Row(processes: 1, isWatched: true, look: 2),
        Row(processes: 30, isWatched: true, look: 2), Row(processes: 31, isWatched: true, look: 3),
        Row(processes: 870, isWatched: true, look: 30), Row(processes: 1112, isWatched: true, look: 39),
        Row(processes: 0, isWatched: false, look: 1), Row(processes: 1, isWatched: false, look: 2),
        Row(processes: 870, isWatched: false, look: 7), Row(processes: 1112, isWatched: false, look: 9),
    ])
    func `it is over at the look that reports the last signature, and until then has its own budget`(row: Row) {
        var mac = AskedMac(running: row.processes, isWatched: row.isWatched)
        var signedBefore = 0
        while !mac.isOver, mac.looks < 100 {
            signedBefore = mac.signed
            mac.look()
        }

        #expect(mac.looks == row.look)
        #expect(mac.isOver && mac.signed == row.processes)
        #expect(row.processes == 0 || signedBefore < row.processes)
        let interval = Duration.seconds(row.isWatched ? 1 : 5)
        #expect(mac.budgets.dropLast().allSatisfy { $0 == .firstPass(for: interval) })
        #expect(mac.budgets.last == .proposed(for: interval))
    }

    @Test(arguments: [ReadFailure.refused, .notSupported, .timedOut])
    func `a program whose signature cannot be read has been asked for`(failure: ReadFailure) {
        var mac = AskedMac(running: 2)
        mac.answers[AskedMac.key(0)] = .failed(failure)
        #expect(mac.lookThatEndsIt() == 2)
        #expect(mac.signed == 1)
        let key = AskedMac.key(0)
        #expect(mac.book.unreadable[key]?.failure == failure)
        #expect(mac.driver.core.state.runningProcesses.first { $0.key == key }?.signing == .unknown(.notReported))
    }

    @Test func `a program that was gone or changed while it was asked for is asked again`() {
        var mac = AskedMac(running: 2)
        mac.answers[AskedMac.key(0)] = .failed(.gone)
        for _ in 0 ..< 5 {
            mac.look()
        }
        #expect(!mac.isOver)
        mac.answers[AskedMac.key(0)] = nil
        #expect(mac.lookThatEndsIt() == 7)
    }

    @Test func `a planner that stops giving answers holds the pass open while programs still wait`() {
        var mac = AskedMac(running: 40)
        mac.answers[AskedMac.key(3)] = .neverReturns
        #expect(mac.lookThatEndsIt(most: 300) == nil)
        #expect(mac.isStuck && mac.signed == 3)
        // The one it stays with exits, and nothing else runs: there is nobody left to ask for.
        mac.processes = []
        mac.look()
        #expect(mac.isOver)
    }

    @Test func `one that exits before it was asked for is not waited for`() {
        var mac = AskedMac(running: 60)
        mac.look()
        mac.processes.removeLast(30)
        mac.look()
        #expect(mac.isOver)
    }

    @Test func `one whose path is not known cannot be asked for`() {
        var mac = AskedMac(running: 2)
        mac.processes[0].executablePath = .unknown(.notReported)
        #expect(mac.lookThatEndsIt() == 2)
        // Nothing at all to ask for: the first look ends it.
        var nobody = AskedMac(running: 1)
        nobody.processes[0].executablePath = .unknown(.notReported)
        #expect(nobody.lookThatEndsIt() == 1)
    }

    /// Signed or not, the answer for the program before is none for the one that runs now.
    @Test(arguments: [true, false])
    func `one that runs another program by then waits for that one's answer`(wasSigned: Bool) {
        var mac = AskedMac(running: 1)
        mac.answers[AskedMac.key(0)] = wasSigned ? .signed : .failed(.refused)
        mac.look()
        mac.runAnother(0, "another")
        mac.look()
        #expect(!mac.isOver)
        #expect(mac.lookThatEndsIt() == 3)
    }

    @Test func `one asked for early that runs another program before the end is waited for too`() {
        var mac = AskedMac(running: 60)
        mac.look()
        mac.look()
        #expect(mac.signed == 30)
        // The first was asked for at the first look; the rest have their answers at the third.
        mac.runAnother(0, "another")
        mac.look()
        #expect(!mac.isOver && mac.signed == 59)
        #expect(mac.lookThatEndsIt() == 4)
    }

    @Test func `one that starts after the first look does not hold it up`() {
        var mac = AskedMac(running: 1)
        mac.look()
        mac.processes.append(Fixture.facts(Fixture.key(900), program: "late"))
        mac.answers[Fixture.key(900)] = .failed(.gone)
        mac.look()
        #expect(mac.isOver)
        // Nor does it begin again for it.
        mac.look()
        #expect(mac.isOver && mac.budgets.last == .proposed(for: .seconds(1)))
    }

    @Test func `one no reader was told of, over the open-record limit, holds it up`() {
        var mac = AskedMac(running: 3, limit: 2)
        for _ in 0 ..< 5 {
            mac.look()
        }
        #expect(!mac.isOver && mac.driver.core.state.processesWaiting.count == 1)
        mac.processes.removeFirst()
        while mac.driver.core.state.processesWaiting.count == 1, mac.looks < 20 {
            #expect(!mac.isOver)
            mac.look()
        }
        #expect(mac.isOver && mac.signed == 2)
    }

    @Test func `it begins with a look that read the whole list`() {
        var mac = AskedMac(running: 0)
        mac.look(fails: true)
        #expect(!mac.isOver)
        mac.isListWhole = false
        mac.look()
        mac.look()
        #expect(!mac.isOver)
        mac.isListWhole = true
        mac.look()
        #expect(mac.isOver)
    }

    @Test func `a look that failed does not end it, and turned off and on again it goes on with what is left`() {
        var mac = AskedMac(running: 60)
        mac.look()
        mac.look()
        mac.look(fails: true)
        #expect(!mac.isOver)
        mac.driver.core.switchOff(at: .seconds(10))
        mac.driver.core.switchOn(at: .seconds(100))
        #expect(mac.lookThatEndsIt() == 4)
        #expect(mac.signed == 60)
    }
}
