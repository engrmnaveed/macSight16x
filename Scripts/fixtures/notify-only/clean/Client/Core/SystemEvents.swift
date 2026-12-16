// SPDX-License-Identifier: Apache-2.0

// The spike's client only listens. A build without the condition below stops here, so no build of the client's sources
// can exist that was not made to listen only. The condition is set by the package (for its tests) and by the spike's
// project (for the extension); `prove-guard` shows that the guard stops a build made without it.
#if !SIGHT_NOTIFY_ONLY
    #error("Spike S6's client only listens: build it with SIGHT_NOTIFY_ONLY in SWIFT_ACTIVE_COMPILATION_CONDITIONS.")
#endif

import EndpointSecurity
#if SWIFT_PACKAGE
    // In the spike's project this file is compiled into the extension's module together with Shared/. The package
    // builds Client/Core as a target of its own so that its tests can reach it; Shared/'s declarations are internal
    // there, and `swift test` builds every target with testing enabled, which this import needs.
    @testable import S6Shared
#endif

// The one place an event kind becomes one of the system's event types. Every type here is a notification of something
// that has already happened: the system waits for nothing the client does. The client hands the system a list of
// `EventKind` and nothing else, so it cannot ask for an event that is not on the list in `Shared/AllowedEvents.swift`.
// SystemConstantsTests holds each mapping to the SDK's constant by name.

extension EventKind {
    /// The system's event type for this kind.
    var systemEvent: es_event_type_t {
        switch self {
        case .processStart: ES_EVENT_TYPE_NOTIFY_EXEC
        case .fork: ES_EVENT_TYPE_NOTIFY_FORK
        case .processEnd: ES_EVENT_TYPE_NOTIFY_EXIT
        case .permissionChange: ES_EVENT_TYPE_NOTIFY_TCC_MODIFY
        case .startupItemAdded: ES_EVENT_TYPE_NOTIFY_BTM_LAUNCH_ITEM_ADD
        case .startupItemRemoved: ES_EVENT_TYPE_NOTIFY_BTM_LAUNCH_ITEM_REMOVE
        case .fileOpen: ES_EVENT_TYPE_NOTIFY_OPEN
        }
    }

    /// The kind a message's event type is, or `nil` for any type not on the allowed list.
    static func of(systemEvent: es_event_type_t) -> EventKind? {
        for kind in ordered where kind.systemEvent == systemEvent {
            return kind
        }
        return nil
    }
}

/// What the system says of a message's action: the client reads a message only when it is a notification.
enum SystemAction {
    static func isNotification(_ action: es_action_type_t) -> Bool {
        action == ES_ACTION_TYPE_NOTIFY
    }
}

/// Code-signing flags the client reads besides those in `Shared/` (`kern/cs_blobs.h`).
enum ClientSigningFlags {
    /// `CS_VALID`, the same bit as `kSecCodeStatusValid` in the Security framework's `CSCommon.h`: everything the
    /// kernel has checked of the signature so far was valid.
    static let valid: UInt32 = 0x0000_0001
}
