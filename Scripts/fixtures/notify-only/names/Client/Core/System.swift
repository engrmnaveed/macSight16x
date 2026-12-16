// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// Deliberate mistakes for Scripts/check-notify-only: Endpoint Security names the client may not use, outside the seam
// and the mapping file. Each refused line is marked `expect`; the unmarked lines are near misses that must pass. This
// file is never built: no target or package includes Scripts/fixtures.

import EndpointSecurity

func refused(_ client: SystemClient, _ message: UnsafePointer<es_message_t>, _ event: es_event_exec_t) {
    // The six calls, anywhere but the seam file.
    var handle: SystemClient?
    _ = es_new_client(&handle) { _, _ in }  // expect: call
    _ = es_subscribe(client, [], 0)  // expect: call
    _ = es_unmute_all_target_paths(client)  // expect: call
    _ = es_invert_muting(client, ES_MUTE_INVERSION_TYPE_PATH)  // expect: call, mute
    _ = es_mute_path(client, "/", ES_MUTE_PATH_TYPE_PREFIX)  // expect: call, mute
    _ = es_delete_client(client)  // expect: call
    // The handler calls es_delete_client when it is done, says a comment.  // expect: call
    // Answers, timing and the cache.
    _ = es_respond_auth_result(client, message, ES_AUTH_RESULT_ALLOW, false)  // expect: respond, authorization
    _ = es_respond_flags_result(client, message, 0, false)  // expect: respond
    let answered = ES_RESPOND_RESULT_ERR_EVENT_TYPE  // expect: respond
    let flags = ES_RESULT_TYPE_FLAGS  // expect: respond
    let reply: es_respond_result_t  // expect: respond
    _ = es_set_deadline_miss_mode(client, ES_DEADLINE_MISS_MODE_FAIL_OPEN)  // expect: deadline
    _ = es_get_deadline_max_milliseconds(client)  // expect: deadline
    let left = message.deadline  // expect: deadline
    _ = es_clear_cache(client)  // expect: cache
    let cleared = ES_CLEAR_CACHE_RESULT_SUCCESS  // expect: cache
    let caching: es_clear_cache_result_t  // expect: cache
    // Authorization events, actions and results.
    let auth = ES_EVENT_TYPE_AUTH_EXEC  // expect: authorization
    let action = ES_ACTION_TYPE_AUTH  // expect: authorization
    let result: es_auth_result_t  // expect: authorization
    // Muting a process, program paths, and every inversion kind but the target path.
    _ = es_mute_process(client, &token)  // expect: mute
    _ = es_unmute_process_events(client, &token, [], 0)  // expect: mute
    _ = es_unmute_all_paths(client)  // expect: mute
    _ = es_mute_path_events(client, "/", ES_MUTE_PATH_TYPE_LITERAL, [], 0)  // expect: mute
    let muted = es_muted_processes(client)  // expect: mute
    let inverted = es_muting_inverted(client, ES_MUTE_INVERSION_TYPE_PROCESS)  // expect: mute
    let paths: es_muted_paths_t  // expect: mute
}

func refusedMore(_ client: SystemClient, _ message: UnsafePointer<es_message_t>, _ event: es_event_exec_t) {
    var handle: SystemClient?
    // Keeping a message, its arguments, environment and descriptors.
    es_retain_message(message)  // expect: retain
    es_release_message(message)  // expect: retain
    let copied = es_copy_message(message)  // expect: retain
    let size = es_message_size(message)  // expect: retain
    let count = es_exec_arg_count(event)  // expect: arguments
    let value = es_exec_env(event, 0)  // expect: arguments
    let descriptor = es_exec_fd(event, 0)  // expect: arguments
    // Other calls, reserved types, notifications and constants.
    _ = es_new_descendants_client(&handle) { _, _ in }  // expect: call
    let subscribed = es_subscriptions(client)  // expect: call
    _ = es_unsubscribe_all(client)  // expect: call
    let hidden = ES_EVENT_TYPE_RESERVED_0  // expect: reserved
    let written = ES_EVENT_TYPE_NOTIFY_WRITE  // expect: notify
    let started = ES_EVENT_TYPE_NOTIFY_EXEC  // expect: notify
    let last = ES_EVENT_TYPE_LAST  // expect: constant
    let success = ES_RETURN_SUCCESS  // expect: constant
    let outcome = ES_NEW_CLIENT_RESULT_SUCCESS  // expect: constant
    let suspended = ES_PROC_SUSPEND_RESUME_TYPE_SUSPEND  // expect: constant
    // Spelled another way: in upper case, in mixed case, in a string, and across a line break.
    ES_RESPOND_AUTH_RESULT(client)  // expect: respond
    _ = Es_new_client(&handle)  // expect: call
    let name = "es_respond_auth_result"  // expect: respond
    _ = es_respond_auth_result  // expect: respond
        (client, message, ES_AUTH_RESULT_DENY, true)  // expect: authorization
    // Near misses: the system's types are names, not calls, and may stand anywhere in the client.
    let type: es_event_type_t = EventKind.fork.systemEvent
    let length = MemoryLayout<es_message_t>.size + MemoryLayout<es_process_t>.stride
}
