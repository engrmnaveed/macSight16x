// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightActorsSessions
import SightCore
import SightNet

/// An enumeration the store keeps as a small integer. The codes are fixed here, once: the store's CHECKs list them and
/// a released code never changes its meaning.
public protocol FlowCoded: Sendable, Hashable, CaseIterable {
    /// The case's code as the store keeps it.
    var code: Int64 { get }
}

public extension FlowCoded {
    /// Reads a stored code, or refuses one no case has.
    init(code: Int64) throws(FlowValueRefusal) {
        guard let found = Self.allCases.first(where: { $0.code == code }) else { throw .unknownCode }
        self = found
    }
}

extension ConnectionProviderID: FlowCoded {
    /// 0 sampling, 1 the content filter, 2 demo (which the store never writes).
    public var code: Int64 {
        switch self {
        case .sampling: 0
        case .contentFilter: 1
        case .demo: 2
        }
    }
}

extension Transport: FlowCoded {
    /// 0 TCP, 1 UDP, 2 anything else.
    public var code: Int64 {
        switch self {
        case .tcp: 0
        case .udp: 1
        case .other: 2
        }
    }
}

extension Direction: FlowCoded {
    /// 0 outbound, 1 inbound.
    public var code: Int64 {
        switch self {
        case .outbound: 0
        case .inbound: 1
        }
    }
}

extension AttributionStrength: FlowCoded {
    /// 0 observed, 1 remembered, 2 incomplete, 3 none.
    public var code: Int64 {
        switch self {
        case .observed: 0
        case .remembered: 1
        case .incomplete: 2
        case .none: 3
        }
    }
}

extension GapReason: FlowCoded {
    /// 0 not running, 1 switched off, 2 fell behind, 3 source failed, 4 subscriber fell behind, 5 not looking,
    /// 6 watch limited, 7 look limited. The tables leave room up to 15, so a later reason needs no table rebuilt; until
    /// one is defined here, a reader gives the gap with a reason that is not known (`FlowGapRecord`).
    public var code: Int64 {
        switch self {
        case .notRunning: 0
        case .switchedOff: 1
        case .fellBehind: 2
        case .sourceFailed: 3
        case .subscriberFellBehind: 4
        case .notLooking: 5
        case .watchLimited: 6
        case .lookLimited: 7
        }
    }
}

extension Coverage: FlowCoded {
    /// 0 exact, 1 sampled, 2 inferred, 3 unavailable.
    public var code: Int64 {
        switch self {
        case .exact: 0
        case .sampled: 1
        case .inferred: 2
        case .unavailable: 3
        }
    }
}

extension ProcessScope: FlowCoded {
    /// 0 the person's own processes, 1 every process.
    public var code: Int64 {
        switch self {
        case .sameUser: 0
        case .allProcesses: 1
        }
    }
}

extension MatchRule: FlowCoded {
    /// 0 a code signature, 1 an executable's path.
    public var code: Int64 {
        switch self {
        case .codeSignature: 0
        case .executablePath: 1
        }
    }
}

extension SessionKind: FlowCoded {
    /// 0 an agent's session, 1 a bot's.
    public var code: Int64 {
        switch self {
        case .agent: 0
        case .bot: 1
        }
    }
}

extension SignatureValidity: FlowCoded {
    /// 0 not checked, 1 invalid, 2 valid without Apple's anchor, 3 anchored to Apple.
    public var code: Int64 {
        switch self {
        case .notChecked: 0
        case .invalid: 1
        case .validWithoutAppleAnchor: 2
        case .anchoredToApple: 3
        }
    }
}

extension NameSource: FlowCoded {
    /// The source of one connection's host name (`flow.host_source`): 0 the flow, 1 a DNS answer, 2 TLS ClientHello.
    public var code: Int64 {
        switch self {
        case .flow: 0
        case .dnsAnswer: 1
        case .tlsClientHello: 2
        }
    }
}

/// What kind of destination an hour's roll-up counts connections to (`flow_hour.class`): never a host or an address,
/// so the year-long tier keeps no browsing history (the lead's ruling on retention, M2-07).
public enum DestinationClass: Sendable, Hashable, CaseIterable, FlowCoded {
    /// An address or a host the knowledge base did not name.
    case unrecognized
    /// This Mac.
    case thisMac
    /// A service the knowledge base names; its key is kept beside the class.
    case service
    /// A far end Sight had and chose not to store.
    case notKept
    /// A far end the provider did not report.
    case notKnown

    /// 0 unrecognized, 1 this Mac, 2 a service (with its key), 3 not kept, 4 not known.
    public var code: Int64 {
        switch self {
        case .unrecognized: 0
        case .thisMac: 1
        case .service: 2
        case .notKept: 3
        case .notKnown: 4
        }
    }
}

/// The name sources a run has, as one stored bit mask: 1 the flow, 2 DNS answers, 4 TLS ClientHello.
public enum NameSourceMask {
    /// The bit of one source.
    public static func bit(of source: NameSource) -> Int64 {
        switch source {
        case .flow: 1
        case .dnsAnswer: 2
        case .tlsClientHello: 4
        }
    }

    /// The mask of a set of sources.
    public static func code(of sources: Set<NameSource>) -> Int64 {
        sources.reduce(0) { $0 | bit(of: $1) }
    }

    /// Reads a stored mask, or refuses one with a bit no source has.
    public static func sources(code: Int64) throws(FlowValueRefusal) -> Set<NameSource> {
        let sources = knownSources(in: code)
        guard self.code(of: sources) == code else { throw .unknownCode }
        return sources
    }

    /// The sources of a stored mask that this version has. One a later version added is left out, so that no more is
    /// said of a run than is known.
    public static func knownSources(in code: Int64) -> Set<NameSource> {
        Set(NameSource.allCases.filter { code & bit(of: $0) != 0 })
    }
}
