// SPDX-License-Identifier: Apache-2.0

import Darwin
import Testing
@testable import TrafficLab

/// How a stand-in ends its shells once the lab is gone.
extension LiveLabTests {
    /// The lab goes while a shell starts 64 `curl`s, one after another. A `curl` that is just being started can miss a
    /// signal to the shell's group, which happened in a third of the tries when there was one signal alone: so there
    /// are many tries. Nobody answers, and a `curl` that is left alive holds its connection for 20 seconds.
    @Test(.timeLimit(.minutes(10)))
    func `a stand-in whose lab is gone leaves no curl behind that its shell was just starting`() throws {
        let folder = try LabFolder(program: Self.program())
        defer { folder.remove() }
        let (listener, port) = try Loopback.listener()
        defer { close(listener) }
        let request = try #require(LabRequest(token: 1, number: 0, hold: 0))
        let target = LabTarget(port: port, request: request)
        for attempt in 1 ... 40 {
            let lifeline = try LabChild.pipe()
            var standIn = try LabChild(
                folder.path(of: .worker), [StandIn.argument], hasInput: true, output: .nothing, lifeline: lifeline.read
            )
            close(lifeline.read)
            standIn.send(StandInOrder.shell(target, count: StandInOrder.mostAtOnce, after: 0).line)
            // The first call says that the shell is at it.
            let isCalled = Self.isReadable(listener, within: 120_000)
            close(lifeline.write)
            var status: Int32 = -1
            waitpid(standIn.pid, &status, 0)
            standIn.closeInput()
            try #require(isCalled)
            #expect(status == 0)
            while Self.isReadable(listener, within: 50), let (caller, _) = Loopback.accept(listener) {
                defer { close(caller) }
                try #require(Self.isLetGoOf(caller), "a curl is alive after its stand-in, in try \(attempt)")
            }
        }
    }

    /// The shell has ended and its child has not. With no time at all the child gets its signal, and nobody looks again
    /// whether it is gone.
    @Test(.timeLimit(.minutes(5)))
    func `a shell is waited for when nobody is left in its group, and not before the time is over`() throws {
        var shell = try Self.shellThatLeftAChild()
        defer {
            shell.closeInput()
            shell.closeOutput()
        }
        #expect(!StandIn.end([shell.pid], within: .zero))
        #expect(Self.isStillToBeWaitedFor(shell.pid))
        #expect(StandIn.end([shell.pid]))
        #expect(!Self.isStillToBeWaitedFor(shell.pid))
        #expect(Self.isLetGoOf(shell.output))
    }

    /// The child is there to take a signal to the group, and takes none.
    @Test(.timeLimit(.minutes(5)))
    func `the number of a shell that was waited for is not signalled`() throws {
        var shell = try Self.shellThatLeftAChild()
        defer { shell.closeOutput() }
        var status: Int32 = 0
        #expect(waitpid(shell.pid, &status, 0) == shell.pid)
        #expect(StandIn.end([shell.pid]))
        // What the child is sent comes back, and it ends when there is no more.
        #expect(shell.send("here"))
        var answer = [UInt8](repeating: 0, count: 16)
        #expect(Self.isReadable(shell.output, within: 10000) && read(shell.output, &answer, answer.count) == 5)
        shell.closeInput()
        #expect(Self.isLetGoOf(shell.output))
    }

    /// A shell that has ended and was not waited for. In its group is a `cat`, which has the shell's input and output.
    private static func shellThatLeftAChild() throws -> LabChild {
        let script = "exec 3<&0; /bin/cat <&3 & :"
        let shell = try LabChild(StandIn.shell, ["-c", script], hasInput: true, output: .pipe, leadsGroup: true)
        var end = siginfo_t()
        try #require(waitid(P_PID, id_t(shell.pid), &end, WEXITED | WNOWAIT) == 0)
        return shell
    }

    private static func isStillToBeWaitedFor(_ child: pid_t) -> Bool {
        var end = siginfo_t()
        return waitid(P_PID, id_t(child), &end, WEXITED | WNOHANG | WNOWAIT) == 0
    }

    /// Whether there is something to read, or to accept, within so many milliseconds.
    private static func isReadable(_ descriptor: Int32, within limit: Int32) -> Bool {
        var ready = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
        return poll(&ready, 1, limit) == 1
    }

    /// Whether nobody has the other end of a connection or a pipe any more, or not for longer than the dead take.
    private static func isLetGoOf(_ descriptor: Int32) -> Bool {
        var chunk = [UInt8](repeating: 0, count: 256)
        while isReadable(descriptor, within: 10000) {
            guard read(descriptor, &chunk, chunk.count) > 0 else { return true }
        }
        return false
    }
}
