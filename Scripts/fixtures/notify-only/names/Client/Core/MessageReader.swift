// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// For Scripts/check-notify-only: the message reader may name pointee, and nothing else here may name the system's
// pointer to a client. This file is never built: no target or package includes Scripts/fixtures.

import EndpointSecurity

func version(of message: UnsafePointer<es_message_t>) -> UInt32 {
    let handle: OpaquePointer? = nil  // expect: pointer
    return message.pointee.version
}
