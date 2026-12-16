// SPDX-License-Identifier: Apache-2.0

// The seam's protocol of a clean spike for Scripts/check-notify-only: one of the two files outside the reader and the
// seam that may hand a message on by its type, on its pinned line. This file is never built: no target or package
// includes Scripts/fixtures.

import EndpointSecurity

protocol EndpointSystem: Sendable {
    associatedtype Client: Sendable

    func newClient(
        _ role: Int,
        handler: @escaping @Sendable (UnsafePointer<es_message_t>) -> Void
    ) -> (outcome: NewClientOutcome, client: Client?)
}
