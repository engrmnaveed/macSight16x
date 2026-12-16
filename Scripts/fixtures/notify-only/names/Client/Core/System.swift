// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// Deliberate mistakes for Scripts/check-notify-only: Endpoint Security names the client may not use, outside the seam
// and the mapping file. Each refused line is marked `expect`; the unmarked lines are near misses that must pass. This
// file is never built: no target or package includes Scripts/fixtures.

import EndpointSecurity

// swiftlint:disable:next line_length
func refused(_ client: SystemClient, _ message: UnsafePointer<es_message_t>, _ event: es_event_exec_t) {  // expect: kind=es_message_t, pointer=UnsafePointer
    // The six calls, anywhere but the seam file.
    var handle: SystemClient?
    _ = es_new_client(&handle) { _, _ in }  // expect: call=es_new_client
    _ = es_subscribe(client, [], 0)  // expect: call=es_subscribe
    _ = es_unmute_all_target_paths(client)  // expect: call=es_unmute_all_target_paths
    // swiftlint:disable:next line_length
    _ = es_invert_muting(client, ES_MUTE_INVERSION_TYPE_PATH)  // expect: call=es_invert_muting, mute=ES_MUTE_INVERSION_TYPE_PATH
    _ = es_mute_path(client, "/", ES_MUTE_PATH_TYPE_PREFIX)  // expect: call=es_mute_path, mute=ES_MUTE_PATH_TYPE_PREFIX
    _ = es_delete_client(client)  // expect: call=es_delete_client
    // The handler calls es_delete_client when it is done, says a comment.  // expect: call=es_delete_client
    // Answers, timing and the cache.
    // swiftlint:disable:next line_length
    _ = es_respond_auth_result(client, message, ES_AUTH_RESULT_ALLOW, false)  // expect: respond=es_respond_auth_result, authorization=ES_AUTH_RESULT_ALLOW
    _ = es_respond_flags_result(client, message, 0, false)  // expect: respond=es_respond_flags_result
    let answered = ES_RESPOND_RESULT_ERR_EVENT_TYPE  // expect: respond=ES_RESPOND_RESULT_ERR_EVENT_TYPE
    let flags = ES_RESULT_TYPE_FLAGS  // expect: respond=ES_RESULT_TYPE_FLAGS
    let reply: es_respond_result_t  // expect: respond=es_respond_result_t
    // swiftlint:disable:next line_length
    _ = es_set_deadline_miss_mode(client, ES_DEADLINE_MISS_MODE_FAIL_OPEN)  // expect: deadline=es_set_deadline_miss_mode
    _ = es_get_deadline_max_milliseconds(client)  // expect: deadline=es_get_deadline_max_milliseconds
    let left = message.deadline  // expect: deadline=deadline
    _ = es_clear_cache(client)  // expect: cache=es_clear_cache
    let cleared = ES_CLEAR_CACHE_RESULT_SUCCESS  // expect: cache=ES_CLEAR_CACHE_RESULT_SUCCESS
    let caching: es_clear_cache_result_t  // expect: cache=es_clear_cache_result_t
    // Authorization events, actions and results.
    let auth = ES_EVENT_TYPE_AUTH_EXEC  // expect: authorization=ES_EVENT_TYPE_AUTH_EXEC
    let action = ES_ACTION_TYPE_AUTH  // expect: authorization=ES_ACTION_TYPE_AUTH
    let result: es_auth_result_t  // expect: authorization=es_auth_result_t
    // Muting a process, program paths, and every inversion kind but the target path.
    _ = es_mute_process(client, &token)  // expect: mute=es_mute_process
    _ = es_unmute_process_events(client, &token, [], 0)  // expect: mute=es_unmute_process_events
    _ = es_unmute_all_paths(client)  // expect: mute=es_unmute_all_paths
    _ = es_mute_path_events(client, "/", ES_MUTE_PATH_TYPE_LITERAL, [], 0)  // expect: mute=es_mute_path_events
    let muted = es_muted_processes(client)  // expect: mute=es_muted_processes
    let inverted = es_muting_inverted(client, ES_MUTE_INVERSION_TYPE_PROCESS)  // expect: mute=es_muting_inverted
    let paths: es_muted_paths_t  // expect: mute=es_muted_paths_t
}

// swiftlint:disable:next line_length
func refusedMore(_ client: SystemClient, _ message: UnsafePointer<es_message_t>, _ event: es_event_exec_t) {  // expect: kind=es_message_t, pointer=UnsafePointer
    var handle: SystemClient?
    // Keeping a message, its arguments, environment and descriptors:
    es_retain_message(message)  // expect: retain=es_retain_message
    es_release_message(message)  // expect: retain=es_release_message
    let copied = es_copy_message(message)  // expect: retain=es_copy_message
    let size = es_message_size(message)  // expect: retain=es_message_size
    let count = es_exec_arg_count(event)  // expect: arguments=es_exec_arg_count
    let value = es_exec_env(event, 0)  // expect: arguments=es_exec_env
    let descriptor = es_exec_fd(event, 0)  // expect: arguments=es_exec_fd
    // Other calls, reserved types, notifications and constants.
    _ = es_new_descendants_client(&handle) { _, _ in }  // expect: call=es_new_descendants_client
    let subscribed = es_subscriptions(client)  // expect: call=es_subscriptions
    _ = es_unsubscribe_all(client)  // expect: call=es_unsubscribe_all
    let hidden = ES_EVENT_TYPE_RESERVED_0  // expect: reserved=ES_EVENT_TYPE_RESERVED_0
    let written = ES_EVENT_TYPE_NOTIFY_WRITE  // expect: notify=ES_EVENT_TYPE_NOTIFY_WRITE
    let started = ES_EVENT_TYPE_NOTIFY_EXEC  // expect: notify=ES_EVENT_TYPE_NOTIFY_EXEC
    let last = ES_EVENT_TYPE_LAST  // expect: constant=ES_EVENT_TYPE_LAST
    let success = ES_RETURN_SUCCESS  // expect: constant=ES_RETURN_SUCCESS
    let outcome = ES_NEW_CLIENT_RESULT_SUCCESS  // expect: constant=ES_NEW_CLIENT_RESULT_SUCCESS
    let suspended = ES_PROC_SUSPEND_RESUME_TYPE_SUSPEND  // expect: constant=ES_PROC_SUSPEND_RESUME_TYPE_SUSPEND
    // Spelled another way: in upper case, in mixed case, in a string, and across a line break.
    ES_RESPOND_AUTH_RESULT(client)  // expect: respond=ES_RESPOND_AUTH_RESULT
    _ = Es_new_client(&handle)  // expect: call=Es_new_client
    let name = "es_respond_auth_result"  // expect: respond=es_respond_auth_result
    _ = es_respond_auth_result  // expect: respond=es_respond_auth_result
        (client, message, ES_AUTH_RESULT_DENY, true)  // expect: authorization=ES_AUTH_RESULT_DENY
    // Near misses: the system's types are names, not calls, and may stand anywhere in the client.
    let type: es_event_type_t = EventKind.fork.systemEvent  // expect: kind=es_event_type_t
    let length = MemoryLayout<es_message_t>.size + MemoryLayout<es_process_t>.stride  // expect: kind=es_message_t
}
