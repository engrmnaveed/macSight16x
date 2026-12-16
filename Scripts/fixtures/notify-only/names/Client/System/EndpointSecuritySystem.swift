// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// Deliberate mistakes for Scripts/check-notify-only in the seam file: one of the six calls a second time or off its
// pinned line, a kind of muting the seam may not use, and names that belong to other files. The unmarked lines are
// what the seam file may hold. This file is never built: no target or package includes Scripts/fixtures.

import EndpointSecurity

final class SystemClient: @unchecked Sendable {
    fileprivate let pointer: OpaquePointer

    fileprivate init(_ pointer: OpaquePointer) {
        self.pointer = pointer
    }
}

final class Other: @unchecked Sendable {}  // expect: sendable

func calls(_ client: SystemClient, _ message: UnsafePointer<es_message_t>) -> Bool {
    var pointer: OpaquePointer?
    let answer = es_new_client(&pointer) { _, message in
        handler(message)
    }
    let again = es_new_client(&pointer) { _, _ in }  // expect: seam
    _ = es_subscribe(client.pointer, [ES_EVENT_TYPE_AUTH_EXEC], 1)  // expect: seam, authorization
    _ = es_mute_process(client.pointer, &token)  // expect: mute
    let process = ES_MUTE_INVERSION_TYPE_PROCESS  // expect: mute
    let version = message.pointee.version  // expect: pointer
    return answer == ES_NEW_CLIENT_RESULT_SUCCESS || ES_RETURN_SUCCESS == ES_RETURN_SUCCESS  // expect: constant
}
