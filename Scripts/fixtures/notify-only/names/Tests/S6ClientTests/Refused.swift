// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// Deliberate mistakes for Scripts/check-notify-only in the tests: no test may make a client, run a program, load code
// or find a function by name, or reach the system target. Each refused line is marked `expect`; the unmarked lines are
// what a test may do. This file is never built: no target or package includes Scripts/fixtures.

import EndpointSecurity
@testable import S6Client
import S6ClientSystem  // expect: import
// swiftlint:disable:next duplicate_imports
@testable import S6ClientSystem  // expect: import
import Network  // expect: import

@Test func refused() {
    var client: OpaquePointer?
    _ = es_new_client(&client) { _, _ in }  // expect: call
    _ = es_new_descendants_client(&client) { _, _ in }  // expect: call
    _ = es_respond_auth_result(client, message, ES_AUTH_RESULT_ALLOW, false)  // expect: respond
    let found = dlsym(handle, "es_new" + "_client")  // expect: loading, call
    let tool = Process()
    tool.executableURL = URL(fileURLWithPath: "/usr/bin/eslogger")  // expect: spawn
    let child = fork()  // expect: spawn
    try Process.run(URL(filePath: "/usr/bin/" + name), arguments: [])  // expect: spawn
    // What a test may do: name the SDK's constants and types, build a message in memory, wait.
    let auth = ES_EVENT_TYPE_AUTH_EXEC
    let action = es_action_type_t(rawValue: 0)
    let version = message.pointee.version
    Thread.sleep(forTimeInterval: 0.01)
}
