// SPDX-License-Identifier: Apache-2.0

import Darwin

/// Processes a measurement starts itself, each `/bin/sleep` with an empty environment and its output thrown away, to
/// stand in for the processes a Mac runs: the measurement reads these and the test process, and no other program.
/// Every `socketEvery`th holds, as its standard input, the client end of a loopback connection to a listener the test
/// opens, of which the test keeps the accepted end.
final class Population {
    enum Failure: Error {
        case spawn(Int32)
    }

    private(set) var pids: [pid_t] = []
    private var descriptors: [Int32] = []

    init(count: Int, socketEvery: Int) throws {
        let (listener, port) = try Loopback.listener()
        descriptors.append(listener)
        for index in 0 ..< count {
            var input: Int32?
            if socketEvery > 0, index % socketEvery == 0 {
                let client = try Loopback.connect(to: port)
                try descriptors.append(Loopback.accept(listener))
                input = client
            }
            defer { input.map { _ = close($0) } }
            try pids.append(Self.spawn(standardInput: input))
        }
    }

    /// Kills and reaps every process it started, and closes its sockets.
    func stop() {
        for pid in pids {
            kill(pid, SIGKILL)
            var status: Int32 = 0
            waitpid(pid, &status, 0)
        }
        pids = []
        descriptors.forEach { close($0) }
        descriptors = []
    }

    deinit {
        stop()
    }

    /// Starts `/bin/sleep 3600` with `standardInput`, or nothing, as its standard input.
    static func spawn(standardInput: Int32?) throws -> pid_t {
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT))
        if let standardInput {
            posix_spawn_file_actions_adddup2(&actions, standardInput, STDIN_FILENO)
        } else {
            posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0)
        }
        posix_spawn_file_actions_addopen(&actions, STDOUT_FILENO, "/dev/null", O_WRONLY, 0)
        posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0)
        let words: [String] = ["/bin/sleep", "3600"]
        let argv: [UnsafeMutablePointer<CChar>?] = words.map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }
        let environment: [UnsafeMutablePointer<CChar>?] = [nil]
        var child: pid_t = 0
        let status = posix_spawn(&child, "/bin/sleep", &actions, &attributes, argv, environment)
        guard status == 0 else { throw Failure.spawn(status) }
        return child
    }
}
