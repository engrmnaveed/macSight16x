// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// What System says and what VoiceOver reads for it, pinned word for word against the frames B16 and F7, copy guide §5
/// and §7 and the plan's §8 and §9. Whether each view attaches its words, and Tab's order, are for the accessibility
/// pass (M1-17); the words a panel and a row are given are checked here through the functions that make them.
struct SystemTextTests {
    private let formatter = FixedRendering.formatter
    private let now = SystemSamples.now
    /// The narrow no-break space the system puts before "AM".
    private let nnbsp = "\u{202F}"

    // MARK: Words shown

    @Test func `the panels are named as the frames name them`() {
        #expect([SystemText.cpu, SystemText.memory, SystemText.network, SystemText.disk, SystemText.battery]
            == ["CPU", "Memory", "Network", "Disk", "Battery"])
    }

    @Test func `the second lines follow the frames, with a middle dot between two clauses`() {
        #expect(SystemText.load("2.41") == "load 2.41")
        #expect(SystemText.installed("24 GB") == "of 24 GB")
        #expect(SystemText.pressure("normal") == "pressure normal")
        #expect([
            SystemText.pressureNormal,
            SystemText.pressureElevated,
            SystemText.pressureHigh,
            SystemText.pressureNotReported,
        ] == ["normal", "elevated", "high", "not reported yet"])
        #expect(SystemText.clauseSeparator == " \u{00B7} ")
        #expect(SystemText.freeOf("994 GB") == "free of 994 GB")
        #expect(SystemText.free == "free")
        #expect(SystemText.timeLeft("5 h 12 min") == "5 h 12 min left")
        #expect(SystemText.untilFull("42 min") == "42 min until full")
    }

    /// Never "warning" (copy guide §1), never "energy impact" (decision #58).
    @Test func `no word is an alarm, and power is not an energy score`() {
        #expect(SystemText.pressureElevated == "elevated")
        #expect(SystemText.power == "Power")
        let words = [
            SystemText.collecting, SystemText.offline, SystemText.protectionOff, SystemText.networkNoUsers,
            SystemText.topUsersTitle, SystemText.power, SystemText.notAvailable,
        ]
        for word in words {
            #expect(!word.localizedCaseInsensitiveContains("warning"))
            #expect(!word.localizedCaseInsensitiveContains("energy impact"))
            #expect(!word.contains("!"))
        }
    }

    @Test func `the legend keys are the frames' words, and a disk key carries its value`() {
        #expect([SystemText.receivedKey, SystemText.sentKey, SystemText.readKey, SystemText.writeKey]
            == ["Received", "Sent", "Read", "Write"])
        #expect(SystemText.keyWithValue("Read", "18 MB/s") == "Read 18 MB/s")
    }

    @Test func `the states are said in the copy guide's words`() {
        #expect(SystemText.collecting == "Collecting. Charts fill in as the minutes pass.")
        #expect(SystemText.offline == "This Mac is offline. Vitals keep running.")
        #expect(SystemText.protectionOff == "Protection is off, so top users are listed by app, not by agent.")
        #expect(SystemText.turnOn == "Turn on")
        #expect(SystemText.noConnectionSince("10:01 AM") == "No connection since 10:01 AM")
        #expect(SystemText.networkNoUsers == "Sight can't see yet how much each app sends or receives.")
        #expect(SystemText.notAvailable == "Not available.")
    }

    @Test func `the table is titled and headed as the plan says`() {
        #expect(SystemText.topUsersTitle == "Top users right now, by app")
        #expect([
            SystemText.appColumn,
            SystemText.processesColumn,
            SystemText.cpuColumn,
            SystemText.memoryColumn,
            SystemText.power,
        ] == ["App", "Processes", "CPU", "Memory", "Power"])
        #expect(SystemText.pid("47102") == "PID 47102")
        #expect(SystemText.processCount("4", isOne: false) == "4 processes")
        #expect(SystemText.processCount("1", isOne: true) == "1 process")
        #expect(SystemText.moreApps("33", isOne: false) == "33 more apps")
        #expect(SystemText.moreApps("1", isOne: true) == "1 more app")
    }

    /// A pid is an identifier and not a quantity: it is written without a separator.
    @Test func `a pid is written whole, never grouped`() {
        let process = SystemTableModel.Process(
            id: ProcessKey(pid: 47102, startMicroseconds: 1),
            name: "node",
            pid: SystemText.pid(String(Int32(47102))),
            cpu: SystemFigure.cpu.readout(.known(0.1), formatter: formatter),
            memory: SystemFigure.memory.readout(.known(1e6), formatter: formatter),
            power: SystemFigure.power.readout(.known(1), formatter: formatter)
        )
        #expect(process.pid == "PID 47102")
    }

    // MARK: Staying current

    /// The words are asked for again at least once a minute while the view is shown.
    @MainActor
    @Test func `the view asks for its words again at least once a minute`() {
        #expect(SystemOverviewView.refreshInterval <= .seconds(60))
        #expect(SystemOverviewView.refreshInterval > .zero)
    }

    /// The third call cancels the refresh, so there are three: a refresh that ends early makes fewer, and one that goes
    /// on makes a fourth. The time limit is for one that neither calls nor ends. It is a long one, because each call
    /// waits for its turn on the main actor behind every test here that draws, and on a busy Mac those can take half an
    /// hour.
    @MainActor
    @Test(.timeLimit(.minutes(60)))
    func `the refresh keeps calling until it is cancelled, and stops then`() async {
        let (calls, call) = AsyncStream<Void>.makeStream()
        let counter = Counter()
        Task { @MainActor in
            await SystemRefresh.every(.milliseconds(5)) {
                counter.count += 1
                if counter.count == 3 {
                    withUnsafeCurrentTask { $0?.cancel() }
                }
                call.yield()
            }
            call.finish()
        }
        var made = 0
        for await _ in calls {
            made += 1
            if made > 3 {
                break
            }
        }
        #expect(made == 3)
    }
}

/// A counter the refresh test's calls add to, on the main actor.
@MainActor
private final class Counter {
    var count = 0
}
