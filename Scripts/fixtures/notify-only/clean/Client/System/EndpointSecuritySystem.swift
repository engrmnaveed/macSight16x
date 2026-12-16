// SPDX-License-Identifier: Apache-2.0

// The seam of a clean spike for Scripts/check-notify-only: the six calls, each once on its pinned line, the one
// unchecked sendable class, and the only constants this file may name. This file is never built: no target or package
// includes Scripts/fixtures.

import EndpointSecurity
#if SWIFT_PACKAGE
    @testable import S6Client
    @testable import S6Shared
#endif

final class SystemClient: @unchecked Sendable {
    fileprivate let pointer: OpaquePointer

    fileprivate init(_ pointer: OpaquePointer) {
        self.pointer = pointer
    }
}

struct EndpointSecuritySystem {
    func newClient(handler: @escaping @Sendable (UnsafePointer<es_message_t>) -> Void) -> SystemClient? {
        var pointer: OpaquePointer?
        let answer = es_new_client(&pointer) { _, message in
            handler(message)
        }
        guard answer.rawValue == 0, let pointer else {
            return nil
        }
        return SystemClient(pointer)
    }

    func subscribe(_ client: SystemClient, to kinds: [EventKind]) -> Bool {
        let events = kinds.map(\.systemEvent)
        let count = UInt32(events.count)
        return es_subscribe(client.pointer, events, count) == ES_RETURN_SUCCESS
    }

    func clearTargetMutes(_ client: SystemClient) -> Bool {
        es_unmute_all_target_paths(client.pointer) == ES_RETURN_SUCCESS
    }

    func invertTargetMuting(_ client: SystemClient) -> Bool {
        es_invert_muting(client.pointer, ES_MUTE_INVERSION_TYPE_TARGET_PATH) == ES_RETURN_SUCCESS
    }

    func muteTarget(_ client: SystemClient, _ path: [CChar], folder: Bool) -> Bool {
        let type = folder ? ES_MUTE_PATH_TYPE_TARGET_PREFIX : ES_MUTE_PATH_TYPE_TARGET_LITERAL
        return es_mute_path(client.pointer, path, type) == ES_RETURN_SUCCESS
    }

    func deleteClient(_ client: SystemClient) {
        _ = es_delete_client(client.pointer)
    }
}
