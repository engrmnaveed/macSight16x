// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What Keep stopped covers: the program's retries, until the session ends or for an hour (policy-engine §6).
@Suite("Kept stops: what they cover")
struct KeptStopsTests {
    static let hour: Int64 = 3_600_000_000

    /// A bench on which the person kept `actor`'s flow stopped, and the hold they answered.
    static func kept(
        _ actor: FlowActor = Holder.session(),
        to destination: FlowDestination = Fixture.named("drop.example")
    ) throws -> (HoldBench, HoldID) {
        var bench = HoldBench()
        let hold = try bench.wait(bench.flow(actor, to: destination))
        #expect(bench.answer(hold, .keepStopped).result == .taken)
        return (bench, hold)
    }

    @Test func `a retry after Keep stopped is stopped at once and named after the hold that was answered`() throws {
        var (bench, hold) = try Self.kept()
        bench.clock.advance(seconds: 90)
        let retry = bench.flow()
        let admission = bench.hold(retry)
        #expect(admission.keptStop == KeptStop(hold: hold, flow: retry.flow, stopped: bench.clock.now))
        #expect(admission.ends.isEmpty)
        #expect(bench.queue.prompt == nil)
    }

    /// Flows of the kept session to the kept host that differ in something else.
    static let retries: [(String, FlowPair.Make)] = [
        ("another port", { $0.flow(to: Places.host("drop.example", port: 22)) }),
        ("another process, as `sudo` starts inside the session", { $0.flow(process: .known(Holder.process(1))) }),
        ("a process that is not known", { $0.flow(process: .unknown(.notReported)) }),
        ("the person's rule", { $0.flow(reason: .rule) }),
        ("Always ask", { $0.flow(reason: .alwaysAsk) }),
        ("a project learned since", { $0.flow(Holder.session(project: .unknown(.notReported))) }),
    ]

    @Test(arguments: retries.indices)
    func `it covers every flow of the session to that host`(_ index: Int) throws {
        var (bench, hold) = try Self.kept()
        let retry = Self.retries[index].1(&bench)
        #expect(bench.hold(retry).keptStop?.hold == hold, "\(Self.retries[index].0)")
    }

    @Test func `it covers the same session and destination only`() throws {
        var (bench, _) = try Self.kept()
        let others = [
            bench.flow(Holder.session(1)), bench.flow(to: Fixture.named("other.example")),
            bench.flow(to: Fixture.named("a.drop.example")), bench.flow(Holder.signedApp),
        ]
        for other in others {
            #expect(bench.hold(other).request != nil)
        }
    }

    @Test func `it covers every session whose hold was on the prompt`() throws {
        var bench = HoldBench()
        let first = try bench.wait(bench.flow(Holder.session(1)))
        let second = try bench.wait(bench.flow(Holder.session(2)))
        bench.answer(first, .keepStopped)
        #expect(bench.hold(bench.flow(Holder.session(1))).keptStop?.hold == first)
        #expect(bench.hold(bench.flow(Holder.session(2))).keptStop?.hold == second)
    }

    /// The review item of a session and a host names the last of its holds, so that is where a retry is counted.
    @Test func `of two holds of one session on the prompt, a retry is counted on the later one`() throws {
        var bench = HoldBench()
        let first = try bench.wait(bench.flow())
        for _ in 1 ..< 32 {
            bench.hold(bench.flow())
        }
        let later = try bench.wait(bench.flow())
        #expect(later != first)
        bench.answer(first, .keepStopped)
        #expect(bench.hold(bench.flow()).keptStop?.hold == later)
        #expect(bench.queue.keptStopCount == 1)
    }

    /// A stop is journaled with the hold it is named after, and that hold's record says where the app went.
    @Test func `a web view's retry is never named after the app's own hold`() throws {
        var (bench, app) = try Self.kept(Holder.signedApp)
        let web = try bench.wait(bench.flow(Holder.signedApp, isBrowser: true))
        #expect(web != app)
        bench.answer(web, .keepStopped)
        #expect(bench.hold(bench.flow(Holder.signedApp, isBrowser: true)).keptStop?.hold == web)
        #expect(bench.hold(bench.flow(Holder.signedApp)).keptStop?.hold == app)
        let passed = bench.flow(Holder.signedApp, isBrowser: true)
        #expect(bench.queue.keptStop(letThrough: passed)?.hold == web)
    }

    @Test func `it covers a program's flows with no known destination, which are one`() throws {
        var (bench, hold) = try Self.kept(to: Places.nowhere)
        for _ in 0 ..< 20 {
            #expect(bench.hold(bench.flow(to: Places.nowhere)).keptStop?.hold == hold)
        }
        #expect(bench.hold(bench.flow()).request != nil)
    }

    @Test(arguments: PromptSight.allCases)
    func `it stands whether or not anybody can be asked, where the default would let an app pass`(
        _ sight: PromptSight
    ) throws {
        var (bench, hold) = try Self.kept(Holder.signedApp)
        bench.setSight(sight)
        #expect(bench.hold(bench.flow(Holder.signedApp)).keptStop?.hold == hold)
    }

    @Test func `another person's flow is not stopped by it`() throws {
        var (bench, _) = try Self.kept()
        let other = bench.flow(isOtherAccount: true)
        #expect(bench.hold(other) == HoldAdmission(outcome: .notHeld, ends: []))
        #expect(bench.queue.keptStop(letThrough: other) == nil)
    }

    /// A browser's memory names no place, so it is one and the same for everybody who uses that browser on this Mac.
    /// Only the check for another person's flow keeps the one from stopping the other.
    @Test func `another person's browser is not stopped by what the person kept stopped in theirs`() throws {
        var bench = HoldBench()
        let hold = try bench.wait(bench.flow(Holder.signedApp, isBrowser: true, reason: .rule))
        bench.answer(hold, .keepStopped)
        let theirs = bench.flow(Holder.signedApp, isOtherAccount: true, isBrowser: true, reason: .noScope)
        #expect(bench.queue.keptStop(letThrough: theirs) == nil)
        let own = bench.flow(Holder.signedApp, isBrowser: true, reason: .noScope)
        #expect(bench.queue.keptStop(letThrough: own)?.hold == hold)
    }

    // MARK: How long it lasts

    static let withoutSession: [FlowActor] = [
        Holder.signedApp, .possibleAgent(signature: Holder.app), .system(strength: .observed), .program,
    ]

    @Test(arguments: withoutSession)
    func `for a program with no session it lasts one hour from the answer`(_ actor: FlowActor) throws {
        var bench = HoldBench()
        let hold = try bench.wait(bench.flow(actor))
        bench.clock.advance(seconds: 20)
        bench.answer(hold, .keepStopped)
        bench.clock.setWall(bySeconds: 7200)
        bench.clock.advance(microseconds: Self.hour - 1)
        #expect(bench.queue.keptStop(letThrough: bench.flow(actor))?.hold == hold)
        #expect(bench.hold(bench.flow(actor)).keptStop?.hold == hold)
        bench.clock.advance(microseconds: 1)
        #expect(bench.queue.keptStop(letThrough: bench.flow(actor)) == nil)
        #expect(bench.hold(bench.flow(actor)).request != nil)
        #expect(bench.queue.keptStopCount == 0)
    }

    @Test func `for a session it lasts until that session ends`() throws {
        var (bench, hold) = try Self.kept()
        bench.clock.advance(microseconds: 30 * Self.hour)
        #expect(bench.hold(bench.flow()).keptStop?.hold == hold)
        bench.queue.sessionEnded(Holder.root(1))
        #expect(bench.hold(bench.flow()).keptStop?.hold == hold)
        bench.queue.sessionEnded(Holder.root())
        #expect(bench.queue.keptStopCount == 0)
        #expect(bench.hold(bench.flow()).request != nil)
    }

    /// The end of a session is told once, so an answer given after it would never be forgotten.
    @Test func `for what a session left running, an answer given after its end lasts one hour`() throws {
        var bench = HoldBench()
        let hold = try bench.wait(bench.flow())
        bench.queue.sessionEnded(Holder.root())
        #expect(bench.queue.prompt?.hold == hold)
        bench.answer(hold, .keepStopped)
        bench.clock.advance(microseconds: Self.hour - 1)
        #expect(bench.hold(bench.flow()).keptStop?.hold == hold)
        bench.clock.advance(microseconds: 1)
        #expect(bench.hold(bench.flow()).request != nil)
        #expect(bench.queue.keptStopCount == 0)
    }

    // MARK: Bounds

    @Test func `past 256 answers the oldest is forgotten, and asked about again`() throws {
        var bench = HoldBench()
        for index in 0 ... KeptStops.most {
            let hold = try bench.wait(bench.flow(to: Fixture.named("h\(index).example")))
            bench.answer(hold, .keepStopped)
        }
        #expect(KeptStops.most == 256)
        #expect(bench.queue.keptStopCount == KeptStops.most)
        #expect(bench.hold(bench.flow(to: Fixture.named("h1.example"))).keptStop != nil)
        #expect(bench.hold(bench.flow(to: Fixture.named("h0.example"))).request != nil)
    }

    @Test func `the ended sessions that are known are the last 64`() {
        var bench = HoldBench()
        for pid in 0 ..< 1000 {
            bench.queue.sessionEnded(Holder.root(Int32(pid)))
        }
        var same = HoldBench()
        for pid in 1000 - KeptStops.mostEnded ..< 1000 {
            same.queue.sessionEnded(Holder.root(Int32(pid)))
        }
        #expect(KeptStops.mostEnded == 64)
        #expect(bench.queue == same.queue)
    }

    @Test func `a flow nothing could repeat is not remembered`() throws {
        var bench = HoldBench()
        let hold = try bench.wait(bench.flow(.program, process: .unknown(.notReported)))
        #expect(bench.answer(hold, .keepStopped).result == .taken)
        #expect(bench.queue.keptStopCount == 0)
    }
}
