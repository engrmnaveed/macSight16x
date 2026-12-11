// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The filter's XPC listener, on the Mach service named in its Info.plist (question 20).
///
/// The listener holds every connection to a code-signing requirement made from fixed text and this build's own team
/// (`PeerRequirement`), with `setConnectionCodeSigningRequirement`, which rejects a peer that does not meet it before
/// this delegate is asked. A build whose signature has no team gets no requirement and does not listen at all.
final class ControlListener: NSObject, NSXPCListenerDelegate {
    private let core: FilterCore
    private var listener: NSXPCListener?

    init(core: FilterCore) {
        self.core = core
    }

    /// Starts listening, or notes why it does not.
    func start(own: OwnSignature) {
        let hostIdentifier = own.identifier.flatMap { identifier in
            identifier.hasSuffix(PeerRequirement.filterSuffix)
                ? String(identifier.dropLast(PeerRequirement.filterSuffix.utf8.count))
                : nil
        }
        guard let requirement = PeerRequirement.text(
                  forPeerOf: .filter, ownTeam: own.team, ownIdentifier: own.identifier
              ),
              let expected = PeerRequirement.serviceName(ownTeam: own.team, hostIdentifier: hostIdentifier)
        else {
            core.notePeerCheck(.noTeam)
            return
        }
        let extensionInfo = Bundle.main.object(forInfoDictionaryKey: "NetworkExtension") as? [String: Any]
        guard let name = extensionInfo?["NEMachServiceName"] as? String, name == expected else {
            core.notePeerCheck(.unexpectedServiceName)
            return
        }
        let listener = NSXPCListener(machServiceName: name)
        listener.setConnectionCodeSigningRequirement(requirement)
        listener.delegate = self
        listener.resume()
        self.listener = listener
        core.notePeerCheck(.required)
    }

    func stop() {
        listener?.invalidate()
        listener = nil
    }

    func listener(_: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: S1FilterControl.self)
        connection.exportedObject = ControlService(core: core)
        connection.resume()
        core.countConnection()
        return true
    }
}

/// What the host may ask of the filter. Each call checks the protocol's version first and answers nothing to another.
final class ControlService: NSObject, S1FilterControl, Sendable {
    private let core: FilterCore

    init(core: FilterCore) {
        self.core = core
    }

    func snapshot(version: Int, reply: @escaping @Sendable (Data?) -> Void) {
        guard version == ControlProtocol.version else {
            reply(nil)
            return
        }
        core.queue.async { [core] in
            reply(core.snapshotData())
        }
    }

    func resetCounters(version: Int, reply: @escaping @Sendable (Bool) -> Void) {
        guard version == ControlProtocol.version else {
            reply(false)
            return
        }
        core.resetCounters()
        reply(true)
    }

    func mark(version: Int, scenario: String, reply: @escaping @Sendable (Bool) -> Void) {
        guard version == ControlProtocol.version, let known = Scenario.named(scenario) else {
            reply(false)
            return
        }
        core.mark(known)
        reply(true)
    }
}
