// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The host's XPC connection to the filter (question 20).
///
/// The connection holds the filter to a code-signing requirement made from fixed text and this build's own team
/// (`PeerRequirement`), set with `setCodeSigningRequirement` before the connection is resumed: a message from a peer
/// that does not meet it invalidates the connection. Every reply is brought back to the main actor.
@MainActor
final class FilterClient {
    private let connection: NSXPCConnection

    /// Connects to `serviceName`. `ended` is called on the main actor when the connection is interrupted (the filter
    /// stopped; the connection can be used again) or invalidated (it cannot), with the event to record.
    init(serviceName: String, requirement: String, ended: @escaping @MainActor (HostEventKind) -> Void) {
        connection = NSXPCConnection(machServiceName: serviceName, options: [])
        connection.remoteObjectInterface = NSXPCInterface(with: S1FilterControl.self)
        connection.setCodeSigningRequirement(requirement)
        connection.interruptionHandler = {
            Task { @MainActor in ended(.connectionInterrupted) }
        }
        connection.invalidationHandler = {
            Task { @MainActor in ended(.connectionInvalidated) }
        }
        connection.resume()
    }

    /// The filter's side of the connection, or `nil` (with `failed` called) when there is none.
    private func remote(failed: @escaping @Sendable () -> Void) -> S1FilterControl? {
        let proxy = connection.remoteObjectProxyWithErrorHandler { _ in failed() }
        guard let control = proxy as? S1FilterControl else {
            failed()
            return nil
        }
        return control
    }

    func snapshot(_ done: @escaping @MainActor (Data?) -> Void) {
        let deliver: @Sendable (Data?) -> Void = { data in
            Task { @MainActor in done(data) }
        }
        remote { deliver(nil) }?.snapshot(version: ControlProtocol.version, reply: deliver)
    }

    func resetCounters(_ done: @escaping @MainActor (Bool) -> Void) {
        let deliver: @Sendable (Bool) -> Void = { result in
            Task { @MainActor in done(result) }
        }
        remote { deliver(false) }?.resetCounters(version: ControlProtocol.version, reply: deliver)
    }

    func mark(_ scenario: Scenario, _ done: @escaping @MainActor (Bool) -> Void) {
        let deliver: @Sendable (Bool) -> Void = { result in
            Task { @MainActor in done(result) }
        }
        remote { deliver(false) }?.mark(version: ControlProtocol.version, scenario: scenario.rawValue, reply: deliver)
    }
}
