// SPDX-License-Identifier: Apache-2.0

import Dispatch
import notify
import SightCore

/// Registers handlers for notify(3) names, behind a seam: the system's in the app, one the tests fire by hand.
struct NotifyCenter: Sendable {
    /// Registers a handler for a name and returns the registration's token, or `nil` when there is none.
    let register: @Sendable (_ name: String, _ handler: @escaping @Sendable () -> Void) -> Int32?
    /// Ends a registration. Its handler is not called after this returns.
    let cancel: @Sendable (_ token: Int32) -> Void

    /// The system's, documented in `notify.h`. Handlers run one at a time on a utility queue of their own.
    static let system: NotifyCenter = {
        let label = SightProduct.bundleIdentifierPrefix + ".vitals.power-notifications"
        let queue = DispatchQueue(label: label, qos: .utility)
        return NotifyCenter(
            register: { name, handler in
                var token: Int32 = 0
                let status = notify_register_dispatch(name, &token, queue) { _ in handler() }
                return status == NOTIFY_STATUS_OK ? token : nil
            },
            cancel: { token in
                notify_cancel(token)
            }
        )
    }()

    /// Registers nothing: for sources made in tests, so that a real notification on the Mac running them cannot
    /// change what they see.
    static let silent = NotifyCenter(register: { _, _ in nil }, cancel: { _ in })
}
