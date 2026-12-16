// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// The handler for Scripts/check-notify-only: it may hand a message on by its type, on its pinned line, and never read
// it. This file is never built: no target or package includes Scripts/fixtures.

import EndpointSecurity

struct MessageHandler {
    func handle(_ message: UnsafePointer<es_message_t>) {
        _ = message[0]  // expect: message=message[
        _ = message.pointee.version  // expect: pointer=pointee
    }
}
