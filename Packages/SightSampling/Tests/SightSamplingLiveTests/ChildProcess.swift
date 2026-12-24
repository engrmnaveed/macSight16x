// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import Testing

extension Tag {
    /// A test that reads this Mac through the live readers. It looks only at the test process, its parent chain and
    /// processes it starts itself, asserts shapes and relations, and prints nothing it read.
    @Tag static var live: Self
}

/// A process the test starts itself, with an empty environment, its standard input on a pipe the test holds, and
/// its output thrown away, or kept on a pipe the test reads. Programs are fixed paths that every Mac has.
final class ChildProcess {
    enum Failure: Error {
        case spawn(Int32)
        case pipe
    }

    /// How many seconds a `/bin/sleep` that only has to be there sleeps: longer than a test may run, so that a slow
    /// test never finds it gone. The test stops it.
    static let outlastingTheTest = "900"

    let pid: pid_t
    private var input: Int32
    private var output: Int32 = -1
    /// What the child wrote that the test has not yet read as a whole line.
    private var written: [UInt8] = []
    /// How many whole lines the test has taken.
    private var linesTaken = 0
    /// Whether the child has closed its output.
    private var isOutputOver = false
    private var reaped = false

    /// Starts `program` with `arguments` (fixed text, never anything read). With `standardInput`, a descriptor the test
    /// holds, the child holds it too as its standard input, in place of a pipe. With `keepingOutput`, its standard
    /// output goes to a pipe that `waitForLine` reads, so that a script can say when it has done something.
    init(_ program: String, _ arguments: [String], standardInput: Int32? = nil, keepingOutput: Bool = false) throws {
        var fds: [Int32] = [0, 0]
        guard pipe(&fds) == 0 else { throw Failure.pipe }
        var outputFDs: [Int32] = [-1, -1]
        if keepingOutput {
            guard pipe(&outputFDs) == 0 else {
                close(fds[0])
                close(fds[1])
                throw Failure.pipe
            }
        }
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        // The child keeps no descriptor but the three set here, so children of tests running side by side never
        // hold each other's pipes.
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT))
        posix_spawn_file_actions_adddup2(&actions, standardInput ?? fds[0], STDIN_FILENO)
        posix_spawn_file_actions_addclose(&actions, fds[1])
        if keepingOutput {
            posix_spawn_file_actions_adddup2(&actions, outputFDs[1], STDOUT_FILENO)
            posix_spawn_file_actions_addclose(&actions, outputFDs[0])
        } else {
            posix_spawn_file_actions_addopen(&actions, STDOUT_FILENO, "/dev/null", O_WRONLY, 0)
        }
        posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0)
        let argv: [UnsafeMutablePointer<CChar>?] = ([program] + arguments).map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }
        let environment: [UnsafeMutablePointer<CChar>?] = [nil]
        var child: pid_t = 0
        let status = posix_spawn(&child, program, &actions, &attributes, argv, environment)
        close(fds[0])
        if keepingOutput {
            close(outputFDs[1])
        }
        guard status == 0 else {
            close(fds[1])
            if keepingOutput {
                close(outputFDs[0])
            }
            throw Failure.spawn(status)
        }
        pid = child
        input = fds[1]
        output = outputFDs[0]
    }

    deinit {
        stop()
    }

    /// Writes a line to the child's standard input.
    func send(_ line: String) {
        let bytes = Array((line + "\n").utf8)
        _ = bytes.withUnsafeBytes { write(input, $0.baseAddress, $0.count) }
    }

    /// Closes the child's standard input.
    func closeInput() {
        if input >= 0 {
            close(input)
            input = -1
        }
    }

    /// Waits until the child writes `line` as a whole line on its standard output, which says `what`. The lines before
    /// it are passed over. The wait is given up, too, once the child has closed its output. Only for a child started
    /// with `keepingOutput`.
    func waitForLine(_ line: String, _ what: String) async throws {
        let wanted = Array(line.utf8)
        var hasFound = false
        try await eventually(what, standing: standing) {
            readOutput()
            hasFound = takeLines(through: wanted)
            return hasFound || isOutputOver
        }
        guard hasFound else {
            throw LiveWait.GaveUp(what, "not so when the child closed its output", standing)
        }
    }

    /// Reads what the child has written until now.
    private func readOutput() {
        var chunk = [UInt8](repeating: 0, count: 256)
        var ready = pollfd(fd: output, events: Int16(POLLIN), revents: 0)
        while output >= 0, !isOutputOver, poll(&ready, 1, 0) == 1 {
            let count = chunk.withUnsafeMutableBytes { read(output, $0.baseAddress, $0.count) }
            isOutputOver = count <= 0
            written += chunk[..<max(0, count)]
        }
    }

    /// Takes the whole lines read, as far as the one wanted, and gives whether it was there.
    private func takeLines(through wanted: [UInt8]) -> Bool {
        while let end = written.firstIndex(of: UInt8(ascii: "\n")) {
            let found = Array(written[..<end])
            written.removeSubrange(...end)
            linesTaken += 1
            if found == wanted {
                return true
            }
        }
        return false
    }

    /// Waits until the child has exited, and leaves it a zombie: not reaped.
    func waitUntilExitedNotReaped(_ what: String = "the child exited, and was not reaped") async throws {
        try await eventually(what, standing: standing) { hasExited }
    }

    /// Whether the child has exited and was not reaped.
    private var hasExited: Bool {
        var info = siginfo_t()
        return waitid(P_PID, id_t(pid), &info, WEXITED | WNOWAIT | WNOHANG) == 0 && info.si_pid == pid
    }

    /// How far the child is, for the text of a test that fails.
    var standing: String {
        let state = if reaped {
            "is reaped"
        } else if hasExited {
            "has exited"
        } else {
            "has not exited"
        }
        return "The child \(state); lines taken from it: \(linesTaken)."
    }

    /// Kills the child if it still runs, and reaps it.
    func stop() {
        closeInput()
        if output >= 0 {
            close(output)
            output = -1
        }
        guard !reaped else { return }
        kill(pid, SIGKILL)
        var status: Int32 = 0
        waitpid(pid, &status, 0)
        reaped = true
    }

    /// Waits until the child exits, reaps it, and gives its exit status: `nil` if a signal ended it.
    func exitStatus() -> Int32? {
        closeInput()
        guard !reaped else { return nil }
        var status: Int32 = 0
        let waited = waitpid(pid, &status, 0)
        reaped = true
        // `WIFEXITED` and `WEXITSTATUS` in `<sys/wait.h>`, which Swift does not import.
        guard waited == pid, status & 0x7F == 0 else { return nil }
        return (status >> 8) & 0xFF
    }

    /// Reaps the child once it has exited.
    func reap() {
        guard !reaped else { return }
        var status: Int32 = 0
        waitpid(pid, &status, 0)
        reaped = true
    }
}
