// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import Network
import NetworkExtension

/// Turns a flow the system hands the filter into `NewFlow`: numbers and fixed cases.
///
/// Called from `handleNewFlow`, so it does no I/O, takes no lock, does not wait and allocates nothing beyond the small
/// values the system's own getters hand back. The host name, the addresses, the tokens and the app's short name are
/// read and classed here and go no further: nothing of them is kept, logged or returned but their class (and the
/// tokens' pid and pid version, held in memory only).
enum FlowReading {
    static func facts(of flow: NEFilterFlow) -> NewFlow {
        let appToken = AuditTokens.read(flow.sourceAppAuditToken)
        let processToken = AuditTokens.read(flow.sourceProcessAuditToken)
        var start: StartRead?
        var startReadNs: UInt64 = 0
        if let app = appToken.facts {
            let before = uptimeNanoseconds()
            start = ProcessReader.startAndName(of: app.pid)
            let after = uptimeNanoseconds()
            startReadNs = after >= before ? after - before : 0
        }
        var facts = NewFlow(
            key: FlowKey(uuid: flow.identifier.uuid),
            isSocket: false,
            direction: direction(flow.direction),
            family: .other,
            transport: .other,
            appToken: appToken,
            processToken: processToken,
            start: start?.start,
            appName: start?.name ?? .notRead,
            startReadNs: startReadNs,
            address: .noEndpoint,
            port: .none,
            hostname: .absent
        )
        if let socket = flow as? NEFilterSocketFlow {
            facts.isSocket = true
            facts.family = SocketClassifier.family(socket.socketFamily)
            facts.transport = SocketClassifier.transport(socket.socketProtocol)
            (facts.address, facts.port) = remote(socket.remoteFlowEndpoint)
            facts.hostname = HostnameReader.facts(of: socket.remoteHostname)
        }
        return facts
    }

    private static func direction(_ value: NETrafficDirection) -> Direction {
        switch value {
        case .outbound: .outbound
        case .inbound: .inbound
        default: .other
        }
    }

    /// The class of the remote address and port.
    private static func remote(_ endpoint: NWEndpoint?) -> (AddressClass, PortClass) {
        guard let endpoint else {
            return (.noEndpoint, .none)
        }
        guard case let .hostPort(host, port) = endpoint else {
            return (.otherEndpoint, .none)
        }
        let portClass = PortClassifier.classify(port.rawValue)
        switch host {
        case let .ipv4(address):
            return (AddressClassifier.ipv4(address.rawValue), portClass)
        case let .ipv6(address):
            return (AddressClassifier.ipv6(address.rawValue), portClass)
        case .name:
            return (.nameOnly, portClass)
        @unknown default:
            return (.otherEndpoint, portClass)
        }
    }
}
