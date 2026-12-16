// SPDX-License-Identifier: Apache-2.0

import EndpointSecurity
#if SWIFT_PACKAGE
    // The package builds Client/System as a target of its own that no test depends on, so that no test binary holds a
    // call into Endpoint Security. In the spike's project, these files share one module with Client/Core and Shared/.
    @testable import S6Client
    @testable import S6Shared
#endif

// The one file of the spike that calls Endpoint Security. Six calls, each in one place below: making a client,
// subscribing it, clearing its target-path mutes, inverting its muting (the target-path kind only), adding one mute
// (the two target kinds only), and ending it. Scripts/check-notify-only pins each call's line. Nothing in the package's
// tests links this file, so no test can make a client.

/// A client the system made.
///
/// Sendable without Swift's check because it holds the system's pointer to the client, which Swift cannot check. The
/// pointer is handed only to the calls below. `ESClient.h` says every call but the one that ends a client is safe from
/// any thread on the same client; that one is made only under the controller's control lock, with no other call on the
/// client running, and the controller never uses the value after it.
final class SystemClient: @unchecked Sendable {
    fileprivate let pointer: OpaquePointer

    fileprivate init(_ pointer: OpaquePointer) {
        self.pointer = pointer
    }
}

/// Endpoint Security, as the seam asks for it.
struct EndpointSecuritySystem: EndpointSystem {
    func newClient(
        _: ClientRole,
        handler: @escaping @Sendable (UnsafePointer<es_message_t>) -> Void
    ) -> (outcome: NewClientOutcome, client: SystemClient?) {
        var pointer: OpaquePointer?
        // The system hands the block the client and the message; the handler is given the message alone.
        let answer = es_new_client(&pointer) { _, message in
            handler(message)
        }
        let outcome = NewClientOutcome.from(raw: answer.rawValue)
        guard outcome == .success else {
            return (outcome, nil)
        }
        guard let pointer else {
            return (.internalError, nil)
        }
        return (.success, SystemClient(pointer))
    }

    func subscribe(_ client: SystemClient, to kinds: [EventKind]) -> Bool {
        let events = kinds.map(\.systemEvent)
        guard !events.isEmpty, let count = UInt32(exactly: events.count) else {
            return false
        }
        return es_subscribe(client.pointer, events, count) == ES_RETURN_SUCCESS
    }

    func clearTargetMutes(_ client: SystemClient) -> Bool {
        es_unmute_all_target_paths(client.pointer) == ES_RETURN_SUCCESS
    }

    func invertTargetMuting(_ client: SystemClient) -> Bool {
        es_invert_muting(client.pointer, ES_MUTE_INVERSION_TYPE_TARGET_PATH) == ES_RETURN_SUCCESS
    }

    func muteTarget(_ client: SystemClient, _ target: MuteTarget) -> Bool {
        guard !target.bytes.isEmpty, !target.bytes.contains(0) else {
            return false
        }
        let path = target.bytes.map { CChar(bitPattern: $0) } + [0]
        let type = switch target.match {
        case .folder: ES_MUTE_PATH_TYPE_TARGET_PREFIX
        case .file: ES_MUTE_PATH_TYPE_TARGET_LITERAL
        }
        return es_mute_path(client.pointer, path, type) == ES_RETURN_SUCCESS
    }

    func deleteClient(_ client: SystemClient) -> Bool {
        es_delete_client(client.pointer) == ES_RETURN_SUCCESS
    }
}
