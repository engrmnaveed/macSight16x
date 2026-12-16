// SPDX-License-Identifier: Apache-2.0

// The message reader of a clean spike for Scripts/check-notify-only: the one file that may name pointee. This file is
// never built: no target or package includes Scripts/fixtures.

import Darwin
import EndpointSecurity
#if SWIFT_PACKAGE
    @testable import S6Shared
#endif

struct MessageReader {
    let message: UnsafePointer<es_message_t>

    var version: UInt32 {
        message.pointee.version
    }

    func isOpen() -> Bool {
        message.pointee.seq_num > 0
    }
}
