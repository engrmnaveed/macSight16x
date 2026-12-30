// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// Programs in a listed browser's place, and those it starts, as time goes on: each is asked about by its own
/// signature, and nothing is kept of where it goes until that is read (store.md §15.9).
struct FlowCorePlaceTests {
    private static let place = ObservedString("/Applications/Example Browser.app")
    private static let browser = ActorKey(of: .app(bundlePath: place))

    private static func itself(_ process: MadeProcess) -> ActorKey {
        ActorKey(of: .program(path: ObservedString(process.path)))
    }

    /// A bench with one process and one connection of it, reported at second 100 of the clock or at another.
    private static func bench(
        _ process: MadeProcess, _ list: BrowserList = MadeProcess.signedBrowsers, at second: Double = 100
    ) -> (bench: CoreBench, flow: MadeFlow) {
        var bench = CoreBench(browsers: list)
        bench.add(process)
        bench.pass(0)
        bench.subscribe()
        bench.subscribeToSessions()
        bench.pass(second)
        let flow = MadeFlow(1, process, at: second)
        bench.look(.appeared(flow.record()))
        return (bench, flow)
    }

    // MARK: - A program that somebody put into the browser

    /// When a signature comes, and what is stored of a connection made before it.
    struct Wait: CustomTestStringConvertible {
        let testDescription: String
        let signedAt: Double?
        /// The latest moment at which the connection is still held.
        let heldUntil: Double
        /// Whether where it goes is stored.
        let isKept: Bool
    }

    static let waits = [
        Wait(testDescription: "at once", signedAt: 0, heldUntil: 100.3, isKept: true),
        Wait(testDescription: "in the fourteenth second", signedAt: 114, heldUntil: 113.9, isKept: true),
        Wait(testDescription: "in the sixteenth second", signedAt: 116, heldUntil: 114.9, isKept: false),
        Wait(testDescription: "never", signedAt: nil, heldUntil: 114.9, isKept: false),
    ]

    /// Fifteen seconds is the most it waits, and what was not kept by then never is. Whose it is is still put right.
    @Test(arguments: waits)
    func `a planted program is stored under its own name once its signature is read`(wait: Wait) {
        let planted = MadeProcess.planted(10, signedAt: wait.signedAt)
        var (bench, flow) = Self.bench(planted)
        bench.pass(wait.heldUntil - bench.now)
        #expect(bench.core.waiting.count == 1)
        #expect(bench.core.queue.items.isEmpty, "nothing is kept meanwhile")
        #expect(bench.core.tail.openCount == 0)
        bench.pass(116 - bench.now)
        #expect(bench.core.waiting.isEmpty)
        bench.commit()
        #expect(bench.isFarEndKept(flow) == wait.isKept)
        #expect(bench.row(flow)?.attribution.actor.key == (wait.isKept ? Self.itself(planted) : Self.browser))
        #expect(bench.core.counts.farEndsNotKept.timeLimit == (wait.isKept ? 0 : 1))
        #expect(bench.core.counts.farEndsNotKept.browser == 0)

        bench.pass(10)
        bench.commit()
        #expect(bench.isFarEndKept(flow) == wait.isKept)
        #expect(bench.row(flow)?.attribution.actor.key == (wait.signedAt == nil ? Self.browser : Self.itself(planted)))
        #expect(!bench.wasFarEndStored(flow) || wait.isKept)
        #expect(bench.sink.refusals.isEmpty)
    }

    /// A program for two kinds of processor has a signature for each half, and somebody can replace the one that this
    /// Mac doesn't run by itself. The file is the browser's own by its path, and by who signed the half that the list
    /// was made by. What is read of a process is the signature of the half that it runs.
    @Test func `another half of the browser's own program is judged by its own signature`() {
        let own = MadeProcess.browser(10)
        var half = MadeProcess.browser(11)
        half.signing = MadeProcess.planted(11).signing
        var (bench, first) = Self.bench(own)
        bench.add(half)
        let second = MadeFlow(2, half, at: 100)
        bench.look(.appeared(second.record()))
        bench.pass(1)
        bench.commit()
        #expect(bench.isFarEndKept(first) == false)
        #expect(bench.row(first)?.attribution.actor.key == Self.browser)
        #expect(bench.isFarEndKept(second) == true)
        #expect(bench.row(second)?.attribution.actor.key == Self.itself(own), "by its path, which is the browser's")
        #expect(bench.sink.refusals.isEmpty)
    }

    /// The seam's word is the same as for a planted one, and so is the folder.
    @Test func `the browser's own program is held for its signature, and is then the browser's`() {
        var browser = MadeProcess.browser(10)
        browser.signedAt = 105
        var (bench, flow) = Self.bench(browser)
        bench.pass(4)
        #expect(bench.core.waiting.count == 1)
        #expect(bench.core.queue.items.isEmpty)
        bench.pass(2)
        bench.commit()
        #expect(bench.isFarEndKept(flow) == false)
        #expect(bench.row(flow)?.attribution.actor.key == Self.browser)
        #expect(bench.core.counts.farEndsNotKept.browser == 1)
        #expect(bench.core.tail.farEnd(of: flow.id)?.remote == FlowFact(flow.remote), "shown while it is recent")
    }

    /// Where nobody can tell who signs there, there is nothing to wait for.
    @Test func `in a place with no known signer nothing waits and nothing is kept`() {
        var (bench, flow) = Self.bench(.planted(10, signedAt: nil), MadeProcess.browsers)
        bench.pass(0.4)
        #expect(bench.core.waiting.isEmpty)
        bench.commit()
        #expect(bench.isFarEndKept(flow) == false)
        #expect(bench.row(flow)?.attribution.actor.key == Self.browser)
    }

    // MARK: - A program that the browser started

    /// It is judged as any program is: by its place and its file's name until its signature is read.
    @Test(arguments: [0, nil] as [Double?])
    func `a program that a browser started elsewhere is an actor of its own`(signedAt: Double?) {
        let started = MadeProcess.started(10, signedAt: signedAt)
        var (bench, flow) = Self.bench(started)
        bench.pass(0.4)
        #expect(bench.core.waiting.isEmpty)
        bench.commit()
        #expect(bench.isFarEndKept(flow) == true)
        #expect(bench.row(flow)?.attribution.actor.key == Self.itself(started))
        #expect(bench.core.counts.farEndsKept.byPath == (signedAt == nil ? 1 : 0))
    }

    @Test func `one that turns out to be the browser's own loses where it went, and its name`() {
        var updater = MadeProcess.started(10, signedAt: 110)
        updater.signing = MadeProcess.browser(10).signing
        var (bench, flow) = Self.bench(updater)
        bench.pass(1)
        bench.commit()
        #expect(bench.isFarEndKept(flow) == true)
        bench.pass(15)
        bench.commit()
        #expect(bench.isFarEndKept(flow) == false)
        #expect(bench.row(flow)?.attribution.actor.key == Self.browser)
        #expect(bench.core.counts.farEndsTakenBack == .of(after: 1))
        #expect(bench.sink.refusals.isEmpty)
    }

    // MARK: - A process that becomes a program of the browser's

    /// Its signature may never be read, as of a browser that was updated and not opened again. Nothing else would then
    /// take back what the process was stored with before. What still waits goes too where that answer was the last one.
    @Test(arguments: [false, true], [false, true])
    func `what a process did before it ran a program in the browser goes at once`(isStored: Bool, isFinal: Bool) {
        var process = MadeProcess(pid: 10, signedAt: isFinal ? 0 : nil)
        // Right after a regular commit, so that the next one, at 120, comes after the process is asked about again.
        var (bench, flow) = Self.bench(process, at: 106)
        bench.pass(1)
        if isStored {
            bench.commit()
        }
        #expect(bench.core.counts.farEndsKept.byPath == (isFinal ? 0 : 1))
        let browser = MadeProcess.browser(10)
        (process.path, process.bundle, process.signedAt) = (browser.path, browser.bundle, nil)
        bench.add(process)
        // After a last answer only another connection of the process has it asked about again.
        bench.look(.appeared(MadeFlow(2, process, at: 107).record()))
        bench.pass(6)
        bench.commit()
        #expect(bench.isFarEndKept(flow) == (isStored && isFinal))
        #expect(bench.wasFarEndStored(flow) == isStored)
        let takenBack = bench.core.counts.farEndsTakenBack
        #expect(takenBack == (isStored ? .of(after: isFinal ? 0 : 1) : .of(before: 1)))
        #expect(bench.sink.refusals.isEmpty)
    }

    // MARK: - The list changes

    /// Three programs of the example app while it is on no list: its own, one that somebody else signed, and one whose
    /// signature is not there. One connection of each is written, and has news waiting. Then one of each waits whole.
    private static func apps() -> (bench: CoreBench, flows: [MadeFlow]) {
        let own = MadeProcess.app(10)
        var (planted, unread) = (MadeProcess.app(11), MadeProcess.app(12))
        planted.path = "/Applications/Example.app/Contents/Helpers/planted"
        planted.signing = MadeProcess.signature("com.example.planted", team: "EXAMPLETM3")
        unread.signedAt = nil
        var bench = CoreBench(browsers: MadeProcess.signedBrowsers)
        bench.add(own, planted, unread)
        bench.pass(0)
        bench.subscribe()
        bench.subscribeToSessions()
        bench.pass(100)
        let processes = [own, planted, unread]
        let written = processes.enumerated().map { MadeFlow($0.offset + 1, $0.element, at: 100) }
        bench.look(.appeared(written[0].record()), .appeared(written[1].record()), .appeared(written[2].record()))
        bench.pass(1)
        bench.commit()
        #expect(written.allSatisfy { bench.isFarEndKept($0) == true })
        let waiting = processes.enumerated().map { MadeFlow($0.offset + 4, $0.element, at: 101) }
        for (flow, later) in zip(written, waiting) {
            bench.send(.updated(flow.record(lastSeen: 101, sighted: false)))
            bench.send(.appeared(later.record()))
        }
        bench.look()
        bench.pass(1)
        #expect(bench.core.queue.items.count == 6)
        return (bench, written + waiting)
    }

    private static let longer = MadeProcess.signedBrowsers.union(BrowserList(
        bundlePaths: [ObservedString("/Applications/Example.app")], signer: .team("EXAMPLETEAM"), signatures: []
    ))

    /// What was stored of the planted program under the app's name keeps its places, and its name: a stated limit. From
    /// then on it has a name of its own.
    @Test func `an app that joins the list takes its own programs along, and no planted one`() {
        var (bench, flows) = Self.apps()
        bench.core.use(Self.longer)
        bench.commit()
        #expect(flows.map { bench.isFarEndKept($0) } == [false, true, false, false, true, false])
        // The store refuses a later record that says otherwise than its row where a connection goes.
        for flow in flows {
            bench.send(.updated(flow.record(lastSeen: bench.now)))
        }
        let later = MadeFlow(7, .app(11), at: bench.now)
        bench.look(.appeared(later.record()))
        bench.pass(1)
        bench.commit()
        #expect(flows.map { bench.isFarEndKept($0) } == [false, true, false, false, true, false])
        #expect(bench.isFarEndKept(later) == true)
        let planted = ObservedString("/Applications/Example.app/Contents/Helpers/planted")
        #expect(bench.row(later)?.attribution.actor.key == ActorKey(of: .program(path: planted)))
        #expect(bench.row(flows[1])?.attribution.actor.key == ActorKey(of: MadeProcess.app(1).actor))

        // It leaves the list again: nothing comes back, and the planted program is the app's to the seam and to Sight.
        bench.core.use(MadeProcess.signedBrowsers)
        let last = [MadeFlow(8, .app(10), at: bench.now), MadeFlow(9, .app(11), at: bench.now)]
        bench.look(.appeared(last[0].record()), .appeared(last[1].record()))
        bench.pass(1)
        bench.commit()
        #expect(flows.map { bench.isFarEndKept($0) } == [false, true, false, false, true, false])
        for flow in last {
            #expect(bench.isFarEndKept(flow) == true)
            #expect(bench.row(flow)?.attribution.actor.key == ActorKey(of: MadeProcess.app(1).actor))
        }
        #expect(bench.sink.refusals.isEmpty)
        #expect(bench.core.counts.changesRefused == 0)
    }

    /// Held under the short list, and decided by the longer one.
    @Test func `what is held is decided by the list that is in use when its signature comes`() {
        var (bench, flow) = Self.bench(.planted(10, signedAt: 105), BrowserList(bundlePaths: [], signatures: []))
        #expect(bench.core.waiting.count == 1)
        bench.core.use(MadeProcess.signedBrowsers)
        bench.pass(4)
        #expect(bench.core.waiting.count == 1)
        bench.pass(2)
        bench.commit()
        #expect(bench.isFarEndKept(flow) == true)
        #expect(bench.row(flow)?.attribution.actor.key == Self.itself(.planted(10)))
    }

    // MARK: - Whose a row is

    @Test func `what is remembered of a row is asked about by its own program`() throws {
        func owner(_ process: MadeProcess, _ list: BrowserList = MadeProcess.signedBrowsers) throws -> FlowOwner {
            let joiner = FlowJoiner(personUserID: 501, agents: .none, browsers: list)
            return try FlowOwner(joiner.attribution(of: .known(process.key), process.answer(at: 0), .init()))
        }
        // Neither its place nor its signature is on the list. That the browser started it says whose it is.
        var updater = MadeProcess.started(10)
        updater.signing = MadeProcess.browser(10).signing
        let empty = BrowserList(bundlePaths: [], signatures: [])
        for list in [MadeProcess.signedBrowsers, empty] {
            #expect(try owner(updater, list).isBrowsers(by: MadeProcess.signedBrowsers))
            #expect(try !owner(.started(10), list).isBrowsers(by: MadeProcess.signedBrowsers))
            #expect(try owner(.browser(10), list).isBrowsers(by: MadeProcess.signedBrowsers))
            #expect(try !owner(.planted(10), list).isBrowsers(by: MadeProcess.signedBrowsers))
            #expect(try owner(.planted(10), list).isBrowsers(by: MadeProcess.browsers))
            #expect(try owner(.helper(10), list).isBrowsers(by: MadeProcess.signedBrowsers))
            // It only may be one, and the store may know better.
            #expect(try !owner(.planted(10, signedAt: nil), list).isBrowsers(by: MadeProcess.signedBrowsers))
        }
        #expect(try owner(.browser(10)) == owner(.browser(10)))
        #expect(try owner(.browser(10)) != owner(.planted(10)))
        for form in try RedactionTests.printed(owner(.planted(10))) {
            #expect(!form.contains("planted"))
        }
    }

    /// A program can open thousands at once, and each change that waits says whose it is.
    @Test func `the connections that one answer is given for hold one owner between them`() throws {
        var (bench, flow) = Self.bench(.planted(10, signedAt: 105))
        for number in 2 ... 5 {
            bench.send(.appeared(MadeFlow(number, .planted(10), at: 100).record()))
        }
        bench.pass(6)
        let owners = bench.core.queue.items.compactMap { item -> FlowOwner? in
            guard case let .change(_, owner) = item else { return nil }
            return owner
        }
        #expect(owners.count == 5)
        let first = try #require(owners.first)
        #expect(owners.allSatisfy { $0.isShared(with: first) })
        #expect(bench.core.open[flow.id]?.owner.isShared(with: first) == true)
    }
}

/// What stands under the name of an app that then joins the list.
extension FlowCorePlaceTests {
    /// Under the app's name nobody can say that it isn't the browser's, so what is stored goes, and what waits is not
    /// handed over, or the store would refuse it. From then on the program has a name of its own.
    @Test func `an unread program that an app started goes along with the app, and has its own name after it`() {
        let started = MadeProcess(pid: 13, bundle: "/Applications/Example.app", signedAt: nil)
        var (bench, stored) = Self.bench(started)
        bench.pass(1)
        bench.commit()
        #expect(bench.isFarEndKept(stored) == true)
        let waits = MadeFlow(2, started, at: 101)
        bench.look(.appeared(waits.record()))
        bench.pass(1)
        #expect(bench.core.queue.items.count == 1)
        bench.core.use(Self.longer)
        bench.commit()
        #expect([stored, waits].map { bench.isFarEndKept($0) } == [false, false])
        #expect(!bench.wasFarEndStored(waits))

        let later = MadeFlow(3, started, at: bench.now)
        bench.look(.appeared(later.record()), .updated(stored.record(lastSeen: bench.now)))
        bench.pass(1)
        bench.commit()
        #expect(bench.isFarEndKept(later) == true)
        #expect(bench.row(later)?.attribution.actor.key == Self.itself(started))
        #expect([stored, waits].map { bench.isFarEndKept($0) } == [false, false])
        #expect(bench.sink.refusals.isEmpty)
    }
}
