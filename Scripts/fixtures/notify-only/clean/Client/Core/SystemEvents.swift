// SPDX-License-Identifier: Apache-2.0

// The mapping file of a clean spike for Scripts/check-notify-only: the guard first, then the seven notifications and
// the notify action, the only Endpoint Security constants this file may name. This file is never built: no target or
// package includes Scripts/fixtures.
#if !SIGHT_NOTIFY_ONLY
    #error("A clean spike is built with SIGHT_NOTIFY_ONLY.")
#endif

import EndpointSecurity
#if SWIFT_PACKAGE
    @testable import S6Shared
#endif

extension EventKind {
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
}

enum SystemAction {
    static func isNotification(_ action: es_action_type_t) -> Bool {
        action == ES_ACTION_TYPE_NOTIFY
    }
}
