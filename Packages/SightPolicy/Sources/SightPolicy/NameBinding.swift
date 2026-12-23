// SPDX-License-Identifier: Apache-2.0

import SightNet

/// Whether a destination's name is tied to the address the flow goes to, or only claimed by the program that opened
/// it (the lead's ruling L1).
///
/// A claimed name can make a verdict stricter and never looser: an agent could open a connection to any address and
/// name a service already in its scope.
public enum NameBinding: Sendable, Hashable, CaseIterable {
    /// Tied to the address by something other than the program: it may match any entry, unless the flow's server name
    /// is another one or the flow has a second name (`FlowDestination.contradictedNames`).
    case bound
    /// Supplied by the program: it may match only an entry that tightens.
    case claimed

    /// How far a name from this source can be trusted to lead to the flow's address.
    ///
    /// - The flow's own name is bound. **Verify** in spike S1 that a program cannot give a flow a name apart from the
    ///   address it connects to, through a proxy or otherwise.
    /// - A DNS answer is claimed. It is bound only if the system's resolver received it, and a `dnsAnswer` does not
    ///   yet say so: the plan proposes that M2-08 record only such answers. Until it does, a program that runs its
    ///   own name server could answer for any name.
    /// - A TLS server name is claimed: the program writes it.
    public init(_ source: NameSource) {
        switch source {
        case .flow: self = .bound
        case .dnsAnswer, .tlsClientHello: self = .claimed
        }
    }
}
