// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
import SightSampling
import SightSamplingLive
import Testing
@testable import TrafficLab

/// What is left of a lab that was killed. The test starts one as a child of its own.
extension LiveLabTests {
    /// The lab is killed as its plan begins, with two and a half minutes of shells still to come, or ten of one shell's
    /// commands. Every stand-in ends, the one whose agent had quit too, and so does a shell that one of them keeps. Who
    /// then has the server's ports is called by nobody.
    @Test(.timeLimit(.minutes(10)), arguments: ["check", "pace"])
    func `a lab that is killed takes its stand-ins with it, and they call nobody after that`(
        command: String
    ) async throws {
        let processes = LabProcesses()
        let lab = try LabChild(Self.program(), [command], hasInput: false, output: .nothing)
        var isKilled = false
        func killTheLab() {
            guard !isKilled else { return }
            isKilled = true
            kill(lab.pid, SIGKILL)
            var status: Int32 = 0
            waitpid(lab.pid, &status, 0)
        }
        defer {
            killTheLab()
            Self.endWhatIsLeft(of: processes)
        }
        let key = try #require(processes.add(lab.pid))

        let running = try await Self.waitForList(of: processes) { list in
            command == "pace"
                ? list.contains { Self.path(of: $0) == StandIn.curl }
                : list.count > LabStage.depth && list.contains { Self.path(of: $0) == StandIn.shell }
        }
        let folder = try #require(running.lazy.compactMap(Self.folder).first)
        defer { try? FileManager.default.removeItem(at: folder) }
        let ports = Self.listeningPorts(of: key)
        #expect(ports.count == LabOwner.allCases.count)

        killTheLab()
        let strangers = ports.compactMap(Self.stranger)
        defer { strangers.forEach { close($0) } }
        #expect(!strangers.isEmpty)
        // A minute is far more than a stand-in takes, and far less than what they had been told to do.
        #expect(LabCheck.all[0].length > .seconds(120) && LabPace.wholeLength > 120)
        _ = try await Self.waitForList(of: processes, atMost: .seconds(60)) { $0.count == 1 }

        // A `curl` that was starting as the lab was killed can still have called. From here on none does.
        _ = Self.calls(to: strangers)
        try await Task.sleep(for: .seconds(4))
        #expect(Self.calls(to: strangers) == 0)
    }

    /// Ends every process on the list but this one, a few times over, so that a test that failed leaves nothing behind.
    private static func endWhatIsLeft(of processes: LabProcesses) {
        for _ in 0 ..< 10 {
            let left = ((try? processes.readProcessList().get())?.processes ?? []).map(\.pid).filter { $0 != getpid() }
            guard !left.isEmpty else { return }
            left.forEach { kill($0, SIGKILL) }
            usleep(20000)
        }
    }

    /// Waits until the list of the lab's processes is as it should be.
    static func waitForList(
        of processes: LabProcesses,
        atMost limit: Duration = .seconds(240),
        _ isSo: ([ProcessFacts]) -> Bool
    ) async throws -> [ProcessFacts] {
        let clock = LabClock()
        while clock.now < limit {
            let list = try processes.readProcessList().get().processes.map { try $0.facts.get() }
            if isSo(list) {
                return list
            }
            try await Task.sleep(for: .milliseconds(5))
        }
        throw LabFailure.notInTime("the list")
    }

    private static func path(of facts: ProcessFacts) -> String? {
        guard case let .known(path) = facts.executablePath else { return nil }
        return path.untrusted
    }

    /// The folder of the lab that a stand-in is of. It is made anew from the one part that differs, so nothing that was
    /// read is used as a path.
    private static func folder(of facts: ProcessFacts) -> URL? {
        path(of: facts)?.split(separator: "/").first { $0.hasPrefix(LabFolder.prefix) }
            .flatMap { UUID(uuidString: String($0.dropFirst(LabFolder.prefix.count))) }
            .map { LabFolder.url(of: $0) }
    }

    /// The ports that a process listens on.
    private static func listeningPorts(of process: ProcessKey) -> [UInt16] {
        guard case let .complete(sockets) = LiveSocketReader().readSockets(of: process, limit: 4096).reading else {
            return []
        }
        return sockets.filter { $0.state == .listening }.map(\.local.port)
    }

    /// A listener on a port that was the lab's, as any program could have it once the lab is gone.
    private static func stranger(on port: UInt16) -> Int32? {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        var isOn: Int32 = 1
        // The connections that the lab closed hold the port for a while.
        setsockopt(descriptor, SOL_SOCKET, SO_REUSEADDR, &isOn, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr = in_addr(s_addr: INADDR_LOOPBACK.bigEndian)
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0, listen(descriptor, 128) == 0 else {
            close(descriptor)
            return nil
        }
        _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL, 0) | O_NONBLOCK)
        return descriptor
    }

    /// How often somebody called since this was last asked.
    private static func calls(to listeners: [Int32]) -> Int {
        listeners.reduce(0) { count, listener in
            var count = count
            while let (caller, _) = Loopback.accept(listener) {
                close(caller)
                count += 1
            }
            return count
        }
    }
}
