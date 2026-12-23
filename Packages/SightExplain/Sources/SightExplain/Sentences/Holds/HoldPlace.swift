// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet
import SightPolicy

/// Where a hold's flows go, as the prompt names it: the one destination every answer but Add to scope covers.
enum HoldPlace: Equatable {
    /// A host on a domain of a service's own.
    case service(ServiceName, host: HostName)
    /// A host the knowledge base has no service for.
    case host(HostName)
    /// A host on a domain many share, or on a service's while the suffix list is not known: Sight knows who serves it
    /// and not whose it is.
    case ownerNotCertain(HostName)
    /// An address with no name bound to it, and whether the program gave one that nothing ties to it.
    case address(InternetAddress, wasGivenName: Bool)
    /// This Mac.
    case thisMac(InternetAddress, port: UInt16?)
    /// Neither a name nor an address is known.
    case notSeen

    /// Reads where an answer reaches, and what the knowledge base says of the host.
    init(_ target: AnswerTarget?, wasGivenName: Bool, in base: DestinationKnowledgeBase) {
        switch target {
        case let .host(host, _):
            self = switch base.lookUp(host) {
            case let .service(match) where !match.isShared: .service(ServiceName(service: match.service), host: host)
            case .service: .ownerNotCertain(host)
            case .thisMacOnly, .notRecognized, .bareAddress, .notAHostName: .host(host)
            }
        case let .address(address): self = .address(address, wasGivenName: wasGivenName)
        case let .thisMac(address, port): self = .thisMac(address, port: port)
        // Only Add to scope reaches a whole service, and `prompt.reach` is read here for Keep stopped.
        case .service, .notKnown, nil: self = .notSeen
        }
    }

    /// The place inside the prompt's sentence: the service, a host whose owner is not certain, or that Sight does not
    /// recognize it. The Where row names the host or the address itself.
    func phrase(atStart: Bool, _ context: SentenceContext) -> String {
        switch self {
        case let .service(name, _):
            SentenceName(service: name).destinationPhrase()
        case let .ownerNotCertain(host) where Destination.ownsAName(host, context):
            SentenceName(host: host, suffixes: context.suffixes).destinationPhrase()
        case .host, .ownerNotCertain, .address:
            (atStart ? HoldPhrase.notRecognizedAtStart : .notRecognized).text()
        case .thisMac where atStart:
            HoldPhrase.programOnThisMacAtStart.text()
        case .thisMac:
            ConnectionPhrase.programOnThisMac.text()
        case .notSeen:
            (atStart ? HoldPhrase.notSeenAtStart : .notSeen).text()
        }
    }

    /// The Where row's name.
    func name(_ context: SentenceContext) -> String {
        switch self {
        case let .service(_, host), let .host(host), let .ownerNotCertain(host):
            SentenceName(host: host, suffixes: context.suffixes).destinationPhrase()
        case let .address(address, _): address.sentenceText
        case .thisMac: RowKey.thisMac.text()
        case .notSeen: RowKey.notKnown.text()
        }
    }

    /// What that name is.
    var kind: HoldText.PlaceKind {
        switch self {
        case .service, .host, .ownerNotCertain: .host
        case .address: .address
        case .thisMac: .thisMac
        case .notSeen: .notKnown
        }
    }

    /// The host whole, where the row cuts it (`SentenceName.init(host:suffixes:)`), or `nil`.
    func wholeHost(_ context: SentenceContext) -> String? {
        switch self {
        case let .service(_, host), let .host(host), let .ownerNotCertain(host):
            let whole = SentenceName(wholeHost: host).destinationPhrase()
            return whole == name(context) ? nil : whole
        case .address, .thisMac, .notSeen: return nil
        }
    }

    /// The service's name beside its host, or `nil`.
    func serviceName() -> String? {
        guard case let .service(name, _) = self else { return nil }
        return SentenceName(service: name).destinationPhrase()
    }

    /// What is known of it, each a whole sentence but for an address of this Mac.
    func facts(_ context: SentenceContext) -> String? {
        switch self {
        case .service: nil
        case .host: RowKey.notRecognized.text() + "."
        case .ownerNotCertain: SignalKey.ownerNotCertain.text() + "."
        case let .address(_, wasGivenName):
            (wasGivenName ? SignalKey.onlyClaimedName : .bareAddress).text() + "."
        case let .thisMac(address, port):
            port.map { Endpoint(address: address, port: $0).sentenceText(formatter: context.formatter) }
                ?? address.sentenceText
        case .notSeen: HoldPromptKey.placeNotSeen.text()
        }
    }

    /// Whether a first contact can be said of it.
    var canBeNew: Bool {
        switch self {
        case .service, .host, .ownerNotCertain, .address: true
        case .thisMac, .notSeen: false
        }
    }
}
