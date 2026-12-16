// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// Deliberate mistakes for Scripts/check-notify-only: the client reading a file, using the network, starting a program,
// handling a signal, waiting, logging, taking input and talking to other processes, each the way a careless or a
// cunning edit might write it. Each refused line is marked `expect`; the unmarked lines are near misses that must
// pass. This file is never built: no target or package includes Scripts/fixtures.

import Darwin

func refusedCalls(_ path: [CChar], _ buffer: inout [UInt8], state: State) {
    // Files: a call, the system's by its module, one across a line break, one kept as a value, one in backticks.
    let descriptor = open(path, O_RDONLY)  // expect: io=O_RDONLY
    let bytes = Darwin.read(descriptor, &buffer, 16)  // expect: io=Darwin.read
    let more = read  // expect: io=read
        (descriptor, &buffer, 16)
    let reader = read  // expect: io=read
    // swiftlint:disable:next no_space_in_method_call
    let gapped = read /* a comment between a name and its call */ (descriptor, &buffer, 16)  // expect: io=read(
    let quoted = `close`(descriptor)  // expect: io=close(
    let exists = access(path, F_OK) == 0  // expect: io=access(
    let info = FileManager.default.contents(atPath: "/etc/hosts")  // expect: io=FileManager
    let text = try String(contentsOfFile: "/etc/hosts")  // expect: io=contentsOfFile
    // The network.
    let socket = socket(AF_INET, SOCK_STREAM, 0)  // expect: network=socket(
    let session = URLSession.shared  // expect: network=URLSession
    // Starting a program, and a switch's case that calls one.
    let child = fork()  // expect: spawn=fork(
    let status = system("/usr/bin/true")  // expect: spawn=system(
    let task = Process()  // expect: spawn=Process
    switch state {
    case fork():  // expect: spawn=fork(
        break
    case system("/usr/bin/true"): break  // expect: spawn=system(
    default:
        break
    }
}

func refusedWaits(_ path: [CChar], _ buffer: inout [UInt8], state: State) {
    // Signals, waiting and ending.
    signal(SIGTERM, SIG_IGN)  // expect: signal=SIGTERM
    let source = DispatchSource.makeSignalSource(signal: SIGTERM)  // expect: signal=makeSignalSource
    let waited = wait(nil)  // expect: hold=wait(
    DispatchQueue.main.sync { }  // expect: hold=.sync {
    semaphore.wait()  // expect: hold=.wait(
    Thread.sleep(forTimeInterval: 1)  // expect: hold=Thread
    exit(0)  // expect: hold=exit
    // Logging observed text, in every form.
    print(path)  // expect: log=print(
    NSLog("%s", path)  // expect: log=NSLog
    os_log("%{public}s", path)  // expect: log=os_log
    let logger = Logger(subsystem: "x", category: "y")  // expect: log=Logger
    // Input: arguments, environment, defaults, the bundle, a kernel value, a user record.
    let arguments = CommandLine.arguments  // expect: input=CommandLine
    let home = getenv("HOME")  // expect: input=getenv
    let defaults = UserDefaults.standard  // expect: input=UserDefaults
    let identifier = Bundle.main.bundleIdentifier  // expect: loading=Bundle
    let version = sysctlbyname("kern.procargs2", nil, nil, nil, 0)  // expect: input=sysctlbyname
    let user = getpwuid(getuid())  // expect: input=getpwuid
    // Other processes: their services, their ports, what is known of them, and their notifications.
    let connection = xpc_connection_create_mach_service("x", nil, 0)  // expect: ipc=xpc_connection_create_mach_service
    let port = task_for_pid(mach_task_self_, 1, &task)  // expect: ipc=task_for_pid
    let name = proc_pidpath(1, &buffer, 16)  // expect: ipc=proc_pidpath
    NotificationCenter.default.post(name: .init("x"), object: nil)  // expect: ipc=NotificationCenter, forge=.init(
    notify_post("x")  // expect: ipc=notify_post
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
