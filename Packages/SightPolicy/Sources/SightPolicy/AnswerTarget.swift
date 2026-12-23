// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// Where an answer reaches: what the words on its control must name (policy-engine §6, §9).
///
/// A name the program only claimed is never one of these. It can name where a browser connected, so it is shown and
/// never stored.
public enum AnswerTarget: Sendable, Hashable {
    /// Every domain of a service's own.
    case service(ServiceKey)
    /// One host, by a name bound to its address. The address is given where the policy cannot hold the name, such as a
    /// single label or more than 16 (`DomainName`): then nothing that lasts can be said about the host, and the same
    /// name at another address is another host.
    case host(HostName, address: InternetAddress?)
    /// One address, with no name bound to it.
    case address(InternetAddress)
    /// This Mac at one address and, for a flow this Mac opened, one port.
    case thisMac(InternetAddress, port: UInt16?)
    /// Neither a name nor an address is known.
    case notKnown
}
