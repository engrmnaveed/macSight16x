// SPDX-License-Identifier: Apache-2.0

// The handler of a clean spike for Scripts/check-notify-only: it hands the message to the reader, by its type on the
// pinned line, and reads nothing of it. This file is never built: no target or package includes Scripts/fixtures.

import EndpointSecurity

struct MessageHandler {
    func handle(_ message: UnsafePointer<es_message_t>) {
        let reader = MessageReader(message: message)
        _ = reader.version
    }
}
