// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// Deliberate mistakes for Scripts/check-notify-only: the client reading a file, using the network, starting a program,
// handling a signal, waiting, logging, taking input and talking to other processes, each the way a careless or a
// cunning edit might write it. Each refused line is marked `expect`; the unmarked lines are near misses that must
// pass. This file is never built: no target or package includes Scripts/fixtures.

import Darwin

func refusedCalls(_ path: [CChar], _ buffer: inout [UInt8], state: State) {
    // Files: a call, the system's by its module, one across a line break, one kept as a value, one in backticks.
    let descriptor = open(path, O_RDONLY)  // expect: io
    let bytes = Darwin.read(descriptor, &buffer, 16)  // expect: io
    let more = read  // expect: io
        (descriptor, &buffer, 16)
    let reader = read  // expect: io
    // swiftlint:disable:next no_space_in_method_call
    let gapped = read /* a comment between a name and its call */ (descriptor, &buffer, 16)  // expect: io
    let quoted = `close`(descriptor)  // expect: io
    let exists = access(path, F_OK) == 0  // expect: io
    let info = FileManager.default.contents(atPath: "/etc/hosts")  // expect: io
    let text = try String(contentsOfFile: "/etc/hosts")  // expect: io
    // The network.
    let socket = socket(AF_INET, SOCK_STREAM, 0)  // expect: network
    let session = URLSession.shared  // expect: network
    // Starting a program, and a switch's case that calls one.
    let child = fork()  // expect: spawn
    let status = system("/usr/bin/true")  // expect: spawn
    let task = Process()  // expect: spawn
    switch state {
    case fork():  // expect: spawn
        break
    case system("/usr/bin/true"): break  // expect: spawn
    default:
        break
    }
}

func refusedWaits(_ path: [CChar], _ buffer: inout [UInt8], state: State) {
    // Signals, waiting and ending.
    signal(SIGTERM, SIG_IGN)  // expect: signal
    let source = DispatchSource.makeSignalSource(signal: SIGTERM)  // expect: signal
    let waited = wait(nil)  // expect: hold
    DispatchQueue.main.sync { }  // expect: hold
    semaphore.wait()  // expect: hold
    Thread.sleep(forTimeInterval: 1)  // expect: hold
    exit(0)  // expect: hold
    // Logging observed text, in every form.
    print(path)  // expect: log
    NSLog("%s", path)  // expect: log
    os_log("%{public}s", path)  // expect: log
    let logger = Logger(subsystem: "x", category: "y")  // expect: log
    // Input: arguments, environment, defaults, the bundle, a kernel value, a user record.
    let arguments = CommandLine.arguments  // expect: input
    let home = getenv("HOME")  // expect: input
    let defaults = UserDefaults.standard  // expect: input
    let identifier = Bundle.main.bundleIdentifier  // expect: input
    let version = sysctlbyname("kern.procargs2", nil, nil, nil, 0)  // expect: input
    let user = getpwuid(getuid())  // expect: input
    // Other processes: their services, their ports, what is known of them, and their notifications.
    let connection = xpc_connection_create_mach_service("x", nil, 0)  // expect: ipc
    let port = task_for_pid(mach_task_self_, 1, &task)  // expect: ipc
    let name = proc_pidpath(1, &buffer, 16)  // expect: ipc
    NotificationCenter.default.post(name: .init("x"), object: nil)  // expect: ipc, forge
    notify_post("x")  // expect: ipc
    // Near misses: members of our own types, declarations of our own, labels, and prose.
    state.sink.write(buffer)
    state.lineage.fork(parent: 1, child: 2)
    let access = FileAccess.read
    state.note(access: access, read: true)
    // An enum that declares cases named like C functions, which are not calls.
    enum Body {
        case fork(parent: Int, child: Int)
        case system(Int)
    }
    // A write cut short by a signal is tried again; the handler reads nothing, prints nothing and exits never.
}
