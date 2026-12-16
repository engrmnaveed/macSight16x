// SPDX-License-Identifier: Apache-2.0

import Foundation
#if SWIFT_PACKAGE
    // In the Xcode project this file is compiled into the host's module together with Shared/. The package builds it as
    // a target of its own (S1HostClient) so that its tests can reach it, and Shared/'s declarations are internal there:
    // `swift test` builds every target with testing enabled, which this import needs.
    @testable import S1Shared
#endif

/// The host's XPC connection to the filter (question 20).
///
/// The connection holds the filter to a code-signing requirement made from fixed text and this build's own team
/// (`PeerRequirement`), set with `setCodeSigningRequirement` before the connection is resumed: a message from a peer
/// that does not meet it invalidates the connection.
///
/// Every closure handed to XPC is `@Sendable` and goes back to the main actor by itself. XPC calls its handlers and
/// replies on the connection's own queue, never the main one. A closure written in this main-actor type and given to a
/// parameter the SDK does not mark sendable would be main-actor isolated, and Swift checks that at run time: XPC
/// calling it on its queue stopped the host with a trap in session 1 (the error handler of
/// `NSXPCConnection.remoteObjectProxyWithErrorHandler`, which the class declares without the sendable mark that its
/// protocol has).
@MainActor
final class FilterClient {
    private let connection: NSXPCConnection

    /// Connects to `serviceName`. `ended` is called on the main actor when the connection is interrupted (the filter
    /// stopped) or invalidated (it cannot be used again), with the event to record.
    init(serviceName: String, requirement: String, ended: @escaping @MainActor (HostEventKind) -> Void) {
        connection = NSXPCConnection(machServiceName: serviceName, options: [])
        connection.remoteObjectInterface = NSXPCInterface(with: S1FilterControl.self)
        connection.setCodeSigningRequirement(requirement)
        connection.interruptionHandler = { @Sendable in
            Task { @MainActor in ended(.connectionInterrupted) }
        }
        connection.invalidationHandler = { @Sendable in
            Task { @MainActor in ended(.connectionInvalidated) }
        }
        connection.resume()
    }

    /// Ends the connection for good. Its invalidation handler is then called once, as for any other invalidation.
    func close() {
        connection.invalidate()
    }

    /// The filter's side of the connection, or `nil` (with `failed` called) when there is none. With a proxy, XPC calls
    /// either the reply or the error handler of each message, exactly once (NSXPCConnection.h).
    private func remote(failed: @escaping @Sendable () -> Void) -> S1FilterControl? {
        let proxy = connection.remoteObjectProxyWithErrorHandler { @Sendable _ in failed() }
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

    /// Asks the filter to set a data mode for ten minutes, by its fixed name and its scope's; `off` ends one.
    func setMode(_ mode: DataMode, scope: DataScope, _ done: @escaping @MainActor (Bool) -> Void) {
        let deliver: @Sendable (Bool) -> Void = { result in
            Task { @MainActor in done(result) }
        }
        remote { deliver(false) }?.setMode(
            version: ControlProtocol.version, mode: mode.rawValue, scope: scope.rawValue, reply: deliver
        )
    }

    /// Asks the filter to apply its settings again, with the loopback rules or without them.
    func setLoopbackRules(_ enabled: Bool, _ done: @escaping @MainActor (Bool) -> Void) {
        let deliver: @Sendable (Bool) -> Void = { result in
            Task { @MainActor in done(result) }
        }
        remote { deliver(false) }?.setLoopbackRules(version: ControlProtocol.version, on: enabled, reply: deliver)
    }
}

/// How long the host waits, in its window's two waits that a reply ends (piece E2).
enum HostWaits {
    /// The second snapshot is asked for this long after a snapshot asked for in the window was received.
    static let secondSnapshotSeconds = 10
    /// A request whose reply has not come this long after it was sent is given up: the window's controls work again,
    /// with a plain message, and a reply that comes later is recorded as such.
    static let replySeconds = 15
}

/// The one request of a kind the host is waiting for a reply to, by number, so that the end of a wait (its reply, or
/// the host giving up on it) ends that request's wait only, and a reply that comes after its wait ended is told apart.
/// A wait always ends: by its reply, or after `HostWaits.replySeconds`.
struct ReplyWait {
    /// The number of the request waited for, or `nil`.
    private(set) var waiting: UInt64?
    private var last: UInt64 = 0

    init() {}

    var isWaiting: Bool {
        waiting != nil
    }

    /// Starts waiting for a new request, in place of any other, and gives its number. A number is never given twice.
    mutating func begin() -> UInt64 {
        last &+= 1
        waiting = last
        return last
    }

    /// Ends the wait for request `number`, by its reply or by giving up on it: `true` when it was the request waited
    /// for, and `false` when its wait had already ended (given up, or a newer request took its place).
    mutating func end(_ number: UInt64) -> Bool {
        guard waiting == number else {
            return false
        }
        waiting = nil
        return true
    }
}

/// Where the host keeps its one client, so that a client's ending clears that client and never a newer one.
///
/// Each client is given a number when it is put in, never given again in the same launch. A handler knows the number
/// of the client it belongs to, and clears the slot only while the slot still holds that number: an interruption or an
/// invalidation of an old connection, which XPC may report after a new client was made, leaves the new one in place.
/// A number, not the object's identity, so that a client freed and another made at the same address are told apart.
struct ClientSlot<Client> {
    private(set) var client: Client?
    private var number: UInt64 = 0

    init() {}

    /// Makes a client with `make`, handing it the number it is given, and keeps it in place of any other.
    mutating func fill(_ make: (UInt64) -> Client) -> Client {
        number &+= 1
        let made = make(number)
        client = made
        return made
    }

    /// Empties the slot and gives back its client, only if the slot holds the client numbered `owner`.
    mutating func clear(owner: UInt64) -> Client? {
        guard owner == number, let cleared = client else {
            return nil
        }
        client = nil
        return cleared
    }
}
