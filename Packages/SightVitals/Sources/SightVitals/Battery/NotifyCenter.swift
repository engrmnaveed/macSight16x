// SPDX-License-Identifier: Apache-2.0

import Dispatch
import notify
import SightCore

/// Registers handlers for notify(3) names, behind a seam: the system's in the app, one the tests fire by hand.
struct NotifyCenter: Sendable {
    /// What a registration came to.
    enum Registration: Sendable, Equatable {
        /// Registered, with the token that ends it.
        case registered(token: Int32)
        /// Refused, with notify(3)'s status number.
        case failed(status: UInt32)
    }

    /// Registers a handler for a name.
    let register: @Sendable (_ name: String, _ handler: @escaping @Sendable () -> Void) -> Registration
    /// Ends a registration. `notify.h` does not promise that no handler runs after this returns: a block already
    /// queued may still run once. That is harmless here, because every handler holds its watcher weakly and only
    /// calls the run's requests, which do nothing once the run has ended.
    let cancel: @Sendable (_ token: Int32) -> Void

    /// The system's, documented in `notify.h`. Handlers run one at a time on one utility queue, which every source
    /// that watches through this center shares.
    static let system: NotifyCenter = {
        let label = SightProduct.bundleIdentifierPrefix + ".vitals.power-notifications"
        let queue = DispatchQueue(label: label, qos: .utility)
        return NotifyCenter(
            register: { name, handler in
                var token: Int32 = 0
                let status = notify_register_dispatch(name, &token, queue) { _ in handler() }
                return status == NOTIFY_STATUS_OK ? .registered(token: token) : .failed(status: UInt32(status))
            },
            cancel: { token in
                notify_cancel(token)
            }
        )
    }()

    /// Whether a refused registration is worth a line in the log: not for `silent`, which refuses by design.
    var isLogged = true

    /// Registers nothing: for sources made in tests, so that a real notification on the Mac running them cannot
    /// change what they see.
    static let silent = NotifyCenter(register: { _, _ in .failed(status: 0) }, cancel: { _ in }, isLogged: false)
}
