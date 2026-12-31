// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightActorsCore
import SightCore
import SightSampling
import SightSamplingLive
import Testing
@testable import TrafficLab

/// The parts of the lab that open sockets and start processes, and one short run of the whole. Everything is on
/// 127.0.0.1, and every process is the test's own.
@Suite(.serialized)
struct LiveLabTests {
    /// Marks the bundle the tests are in, beside which the lab's program is built.
    private final class Here {}

    /// The lab's own program.
    static func program() throws -> String {
        var folder = Bundle(for: Here.self).bundleURL
        for _ in 0 ..< 4 {
            folder = folder.deletingLastPathComponent()
            let path = folder.appending(path: "traffic-lab").path(percentEncoded: false)
            if FileManager.default.isExecutableFile(atPath: path) {
                return path
            }
        }
        throw LabFailure.notMade("the lab's program was not built beside the tests")
    }

    /// Asks the server for something, and gives the client's socket.
    private static func ask(_ bytes: [UInt8], port: UInt16) throws -> Int32 {
        let socket = try Loopback.connect(to: port)
        _ = bytes.withUnsafeBytes { write(socket, $0.baseAddress, $0.count) }
        return socket
    }

    /// Everything the server sends until it closes, or `nil` if it takes longer than anything should.
    private static func answer(on socket: Int32) -> [UInt8]? {
        defer { close(socket) }
        var received: [UInt8] = []
        var ready = pollfd(fd: socket, events: Int16(POLLIN), revents: 0)
        while poll(&ready, 1, 120_000) == 1 {
            var chunk = [UInt8](repeating: 0, count: 256)
            let count = chunk.withUnsafeMutableBytes { read(socket, $0.baseAddress, $0.count) }
            guard count > 0 else { return received }
            received += chunk[..<count]
        }
        return nil
    }

    // MARK: The server

    @Test(.timeLimit(.minutes(5)))
    func `the server holds a connection as long as it is asked to, and notes when it was open`() async throws {
        let clock = LabClock()
        let server = try LabServer(for: [.first, .program], clock: clock)
        defer { server.stop() }
        let port = try #require(server.ports[.program])
        let request = try #require(LabRequest(token: server.token, number: 5, hold: 200))
        let before = clock.now
        #expect(try Self.answer(on: Self.ask(request.bytes, port: port)) == LabRequest.answer)
        var all = server.takeServed()
        while all.isEmpty, clock.now < .seconds(120) {
            try await Task.sleep(for: .milliseconds(5))
            all = server.takeServed()
        }
        let served = try #require(all.first)
        #expect(served.owner == .program)
        #expect(served.number == 5)
        #expect(served.accepted >= before)
        #expect(served.life >= .milliseconds(200))
        #expect(served.completed)
        #expect(served.closed >= served.answered && served.closed <= clock.now)
        #expect(server.answered == 1 && server.refused == 0)
    }

    @Test(.timeLimit(.minutes(5)))
    func `the server closes a connection that is not the lab's, and counts none`() throws {
        let server = try LabServer(for: [.first], clock: LabClock())
        defer { server.stop() }
        let port = try #require(server.ports[.first])
        #expect(try Self.answer(on: Self.ask(Array("GET / HTTP/1.0\r\n\r\n".utf8), port: port)) == [])
        #expect(server.takeServed().isEmpty)
        #expect(server.answered == 0 && server.refused == 1)
    }

    @Test func `a listener is on the loopback address alone`() throws {
        let (listener, port) = try Loopback.listener()
        defer { close(listener) }
        var found = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let named = withUnsafeMutablePointer(to: &found) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(listener, $0, &length) }
        }
        #expect(named == 0)
        #expect(UInt32(bigEndian: found.sin_addr.s_addr) == INADDR_LOOPBACK)
        #expect(UInt16(bigEndian: found.sin_port) == port)
    }

    // MARK: The list of processes

    /// A shell that starts a child and exits: the child has no parent of the lab's any more, and is listed all the
    /// same.
    @Test(.timeLimit(.minutes(5)))
    func `the list holds the lab's own processes, those that lost their parent too, and no other`() async throws {
        let processes = LabProcesses()
        var shell = try LabChild("/bin/sh", ["-c", "/bin/sleep 900 & read line"], hasInput: true, output: .nothing)
        let parent = try #require(processes.add(shell.pid))
        let three = try await Self.waitForList(of: processes) { list in
            list.count == 3 && list.contains { $0.parent == .known(parent) }
        }
        let child = try #require(three.first { $0.parent == .known(parent) }).key
        let own = try #require(processes.add(getpid()))
        #expect(Set(three.map(\.key)) == [parent, child, own])
        // Reading a process puts it on the list only if its parent is on it. The test's own parent is none of the
        // lab's.
        _ = try processes.readProcess(getppid()).facts.get()
        #expect(try Set(processes.readProcessList().get().processes.map(\.pid)) == [parent.pid, child.pid, own.pid])

        kill(shell.pid, SIGKILL)
        var status: Int32 = 0
        waitpid(shell.pid, &status, 0)
        let two = try await Self.waitForList(of: processes) { $0.count == 2 }
        #expect(two.contains { $0.key == child && $0.parent != .known(parent) })

        kill(child.pid, SIGKILL)
        shell.closeInput()
        _ = try await Self.waitForList(of: processes) { $0.count == 1 }
    }

    // MARK: The shell that is kept

    /// Were they left among its children, the fork watch would read each again after every look, and ten minutes of
    /// `pace` would cost more and more.
    @Test(.timeLimit(.minutes(5)))
    func `a kept shell runs each command it is given, and none that has ended stays among its children`() async throws {
        let server = try LabServer(for: [.first], clock: LabClock())
        defer { server.stop() }
        let processes = LabProcesses()
        var shell = try LabChild(StandIn.shell, ["-c", StandIn.keptScript], hasInput: true, output: .nothing)
        defer {
            shell.closeInput()
            var status: Int32 = 0
            waitpid(shell.pid, &status, 0)
        }
        let port = try #require(server.ports[.first])
        for number in 1 ... 3 {
            let request = try #require(LabRequest(token: server.token, number: number, hold: 20))
            shell.send(LabTarget(port: port, request: request).address)
        }
        let clock = LabClock()
        var children: [Int32] = []
        repeat {
            try await Task.sleep(for: .milliseconds(5))
            children = try processes.readChildren(of: #require(processes.add(shell.pid))).get()
        } while (server.answered < 3 || !children.isEmpty) && clock.now < .seconds(120)
        #expect(server.answered == 3)
        #expect(children.isEmpty)
    }

    // MARK: All of it

    /// A short run of the whole lab, held to what does not depend on how fast the Mac is. It says little of the
    /// sampler that its own tests do not; it says that the lab runs, on GitHub's Macs too.
    ///
    /// It is told of a Mac that is quiet at the start and busy at the end, whatever this one is: so it judges no share,
    /// and does not end like a pass.
    @Test(.timeLimit(.minutes(10)))
    func `a short run holds`() async throws {
        let check = LabCheck(
            interval: .seconds(1),
            length: .seconds(8),
            size: LabPlan.Size(lives: [500, 2000], perLife: 12, childHolds: [300], perChildHold: 8, bursts: [8]),
            hasDrill: true,
            rules: LabRules(holdsShares: true)
        )
        let loads = [0, Double(LabReport.cores) + 1]
        var asked = 0
        let outcome = try await check.run(program: Self.program()) {
            asked += 1
            return asked <= loads.count ? loads[asked - 1] : nil
        }
        #expect(asked == 2 && outcome.loads == loads)
        #expect(outcome.broken.isEmpty, "\(check.lines(outcome).joined(separator: "\n"))")
        #expect(LabCheck.conclusion(of: [outcome]).status == (outcome.broken.isEmpty ? 4 : 1))
        #expect(outcome.findings.right > 12)
        #expect(outcome.findings.browserSeen > 0)
        #expect(outcome.findings.serverEnds > 0)
        #expect(outcome.findings.spansWithoutALook >= 2)
        #expect(outcome.memoryEvictions == 0)
    }

    /// Four seconds of `pace`. They cannot spend the budget's burst, so no Mac brings the watch to its limit in them.
    /// How much is seen depends on how busy the Mac is, and is not judged.
    @Test(.timeLimit(.minutes(10)))
    func `a short run at the ordinary pace makes every command, and stays within the budget`() async throws {
        let pace = LabPace(interval: .seconds(1), seconds: 4)
        let outcome = try await pace.run(program: Self.program())
        let found = outcome.figures
        #expect(pace.missing(outcome).isEmpty)
        #expect(found.made == 8)
        #expect(found.seen > 0)
        #expect(found.limited == nil && found.pollsPutOff == 0 && found.noticesHeldBack == 0)
        // At the least the rounds that found each command.
        #expect(found.spent >= UInt64(found.made * outcome.budget.perRound))
    }

    // MARK: What the command runs, as tests that run only when asked for

    /// Which of the lab's long runs was asked for (`SIGHT_MEASURE`), as the sampler's own measurements are:
    ///
    ///     SIGHT_MEASURE=traffic-lab swift test -c release -Xswiftc -enable-testing \
    ///         --package-path Scripts/traffic-lab --filter LiveLabTests
    ///
    /// `traffic-lab` is the check, and `traffic-lab-soak` the soak, of `SIGHT_MEASURE_MINUTES` minutes (60).
    static var measure: String? {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE"]
    }

    @Test(.enabled(if: measure == "traffic-lab"), .timeLimit(.minutes(30)))
    func `the check holds`() async throws {
        let status = try await LabCommand.run(arguments: ["check"], program: Self.program()) { print($0) }
        if let why = Self.whyNoPass(status) {
            Issue.record("\(why)")
        }
    }

    /// Why the exit status of a check is no pass, or `nil` for 0, which alone is one. A check that did not judge the
    /// shares is told apart from one that does not hold.
    private static func whyNoPass(_ status: Int32) -> String? {
        switch status {
        case 0: nil
        case LabCheck.sharesNotJudged:
            "NOT JUDGED: this Mac was too busy to judge the shares. Run the check again on a quiet one."
        default: "The check ended with status \(status). Its last lines say why."
        }
    }

    @Test func `only a check that held and was judged passes`() {
        #expect(Self.whyNoPass(0) == nil)
        #expect(Self.whyNoPass(4)?.hasPrefix("NOT JUDGED") == true)
        for status: Int32 in 1 ... 3 {
            #expect(Self.whyNoPass(status)?.contains("status \(status)") == true)
        }
    }

    @Test(.enabled(if: measure == "traffic-lab-soak"), .timeLimit(.minutes(120)))
    func `the soak holds`() async throws {
        let minutes = ProcessInfo.processInfo.environment["SIGHT_MEASURE_MINUTES"] ?? "60"
        let arguments = ["soak", "--minutes", minutes]
        #expect(try await LabCommand.run(arguments: arguments, program: Self.program()) { print($0) } == 0)
    }
}
