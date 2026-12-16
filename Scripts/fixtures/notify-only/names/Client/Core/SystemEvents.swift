// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// For Scripts/check-notify-only: the mapping file may name the seven notifications and the notify action, and nothing
// else of the system's constants. This file is never built: no target or package includes Scripts/fixtures.

import EndpointSecurity

// swiftlint:disable:next cyclomatic_complexity
func systemEvent(_ kind: EventKind) -> es_event_type_t {
    switch kind {
    case .processStart: ES_EVENT_TYPE_NOTIFY_EXEC
    case .fork: ES_EVENT_TYPE_NOTIFY_FORK
    case .processEnd: ES_EVENT_TYPE_NOTIFY_EXIT
    case .permissionChange: ES_EVENT_TYPE_NOTIFY_TCC_MODIFY
    case .startupItemAdded: ES_EVENT_TYPE_NOTIFY_BTM_LAUNCH_ITEM_ADD
    case .startupItemRemoved: ES_EVENT_TYPE_NOTIFY_BTM_LAUNCH_ITEM_REMOVE
    case .fileOpen: ES_EVENT_TYPE_NOTIFY_OPEN
    case .fileWrite: ES_EVENT_TYPE_NOTIFY_WRITE  // expect: notify=ES_EVENT_TYPE_NOTIFY_WRITE
    case .authorizedStart: ES_EVENT_TYPE_AUTH_EXEC  // expect: authorization=ES_EVENT_TYPE_AUTH_EXEC
    // swiftlint:disable:next line_length
    case .notified: ES_ACTION_TYPE_AUTH == ES_ACTION_TYPE_NOTIFY ? .last : .last  // expect: authorization=ES_ACTION_TYPE_AUTH
    case .last: ES_EVENT_TYPE_LAST  // expect: constant=ES_EVENT_TYPE_LAST
    }
}
