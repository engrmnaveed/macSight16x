// SPDX-License-Identifier: Apache-2.0

import Darwin

/// A process the lab or one of its stand-ins started: with no environment, nothing open but what is given here, and its
/// errors thrown away.
struct LabChild {
    /// The start failed, with its error number.
    struct Failure: Error {
        let call: String
        let number: Int32
    }

    /// Where the child's output goes.
    enum Output {
        /// Nowhere.
        case nothing
        /// Where the output of the process that starts it goes.
        case inherited
        /// To a pipe that is read here.
        case pipe
    }

    let pid: pid_t

    /// The end of its input that is written here, or -1 when it has none.
    private(set) var input: Int32 = -1

    /// The end of its output that is read here, or -1.
    private(set) var output: Int32 = -1

    /// Starts a program by its path. The arguments are the lab's own text, never anything read.
    ///
    /// With a `lifeline`, the child has that descriptor too, as `StandIn.lifeline`. With `leadsGroup` it begins a
    /// process group of its own, so that whoever started it can end it with all that it started.
    init(
        _ program: String,
        _ arguments: [String],
        hasInput: Bool,
        output kind: Output,
        lifeline: Int32? = nil,
        leadsGroup: Bool = false
    ) throws(Failure) {
        let toChild = try hasInput ? Self.pipe() : (read: -1, write: -1)
        let fromChild = try kind == .pipe ? Self.pipe() : (read: -1, write: -1)
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        if hasInput {
            posix_spawn_file_actions_adddup2(&actions, toChild.read, STDIN_FILENO)
        } else {
            posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0)
        }
        switch kind {
        case .nothing: posix_spawn_file_actions_addopen(&actions, STDOUT_FILENO, "/dev/null", O_WRONLY, 0)
        case .inherited: posix_spawn_file_actions_addinherit_np(&actions, STDOUT_FILENO)
        case .pipe: posix_spawn_file_actions_adddup2(&actions, fromChild.write, STDOUT_FILENO)
        }
        posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0)
        // Last of all: its number may be that of a pipe's end, which was needed until here.
        if lifeline == StandIn.lifeline {
            posix_spawn_file_actions_addinherit_np(&actions, StandIn.lifeline)
        } else if let lifeline {
            posix_spawn_file_actions_adddup2(&actions, lifeline, StandIn.lifeline)
        }
        var started: pid_t = 0
        let status = Self.spawn(&started, program, &actions, arguments, leadsGroup: leadsGroup)
        for descriptor in [toChild.read, fromChild.write] where descriptor >= 0 {
            close(descriptor)
        }
        guard status == 0 else {
            for descriptor in [toChild.write, fromChild.read] where descriptor >= 0 {
                close(descriptor)
            }
            throw Failure(call: "posix_spawn", number: status)
        }
        pid = started
        input = toChild.write
        output = fromChild.read
    }

    /// Writes a line to its input. A child that is gone takes nothing, and `false` says so.
    @discardableResult
    func send(_ line: String) -> Bool {
        let bytes = Array((line + "\n").utf8)
        var sent = 0
        while sent < bytes.count {
            let count = bytes[sent...].withUnsafeBytes { write(input, $0.baseAddress, $0.count) }
            if count < 0, errno == EINTR {
                continue
            }
            guard count > 0 else { return false }
            sent += count
        }
        return true
    }

    /// Closes its input, which tells a stand-in to finish what it has and exit.
    mutating func closeInput() {
        if input >= 0 {
            close(input)
            input = -1
        }
    }

    /// Closes what is read of it.
    mutating func closeOutput() {
        if output >= 0 {
            close(output)
            output = -1
        }
    }

    /// A pipe. No child has either end but by being given it: each starts with nothing else open.
    static func pipe() throws(Failure) -> (read: Int32, write: Int32) {
        var ends: [Int32] = [-1, -1]
        guard Darwin.pipe(&ends) == 0 else { throw Failure(call: "pipe", number: errno) }
        // A write to a child that is gone fails, and ends no process.
        _ = fcntl(ends[1], F_SETNOSIGPIPE, 1)
        for end in ends {
            _ = fcntl(end, F_SETFD, FD_CLOEXEC)
        }
        return (ends[0], ends[1])
    }

    private static func spawn(
        _ pid: inout pid_t,
        _ program: String,
        _ actions: inout posix_spawn_file_actions_t?,
        _ arguments: [String],
        leadsGroup: Bool
    ) -> Int32 {
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        // Whatever the process that starts it does with these two, the child does what every program does.
        var defaults = sigset_t()
        sigemptyset(&defaults)
        sigaddset(&defaults, SIGCHLD)
        sigaddset(&defaults, SIGPIPE)
        posix_spawnattr_setsigdefault(&attributes, &defaults)
        posix_spawnattr_setpgroup(&attributes, 0)
        let group = leadsGroup ? POSIX_SPAWN_SETPGROUP : 0
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF | group))
        let words: [UnsafeMutablePointer<CChar>?] = ([program] + arguments).map { strdup($0) } + [nil]
        defer { words.forEach { free($0) } }
        let environment: [UnsafeMutablePointer<CChar>?] = [nil]
        return posix_spawn(&pid, program, &actions, &attributes, words, environment)
    }
}
