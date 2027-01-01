// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightFlows
import SightNet
import SightPolicy

extension Destination {
    /// Where a stored connection went, or `nil` when its provider did not say, which no page has words for: such a
    /// connection counts as one that could not be read.
    ///
    /// A far end that was not kept reads as a browser's only where Sight knows that a listed browser connected, or that
    /// the program of the agent's session is one of them. This Mac reads as this Mac whatever name came with the
    /// address, by the port the store knows it by. Only a name tied to the address names a place; one that the program
    /// gave goes beside it as a claim. Another account's connection has no name, whatever is stored with it
    /// (`../decisions.md` #62 a).
    static func stored(
        _ record: FlowRecord,
        account: Subject.Account,
        names: DayNames
    ) throws(InputRefusal) -> Destination? {
        let facts = record.facts
        guard !facts.isFarEndNotKept else {
            return notKept(of: record.attribution, names.browsers)
        }
        guard case let .known(remote) = facts.remote else { return nil }
        let given = try GivenName(account == .person ? facts.hostName : .unknown(.notReported))
        guard let port = record.destination.portOfThisMac else {
            return try elsewhere(remote.address, given, names: names)
        }
        return Destination(
            naming: .thisMac(name: nil, port: port),
            claim: given.claim,
            category: nil,
            ownerKnown: false
        )
    }

    /// Sight keeps no place of a browser, a session it treats as one or the system's web helper. Other programs
    /// could not be told from a browser in time.
    private static func notKept(of attribution: FlowAttribution, _ browsers: BrowserList) -> Destination {
        if let program = attribution.rootProgram {
            return browsers.standing(of: program).isBrowser ? .ofBrowsersSession : .notKept
        }
        if browsers.isKnownBrowser(attribution) {
            return .ofBrowser
        }
        return browsers.isWebView(attribution) ? .ofWebView : .notKept
    }

    private static func elsewhere(
        _ address: InternetAddress,
        _ given: GivenName,
        names: DayNames
    ) throws(InputRefusal) -> Destination {
        guard let host = given.bound else {
            return Destination(
                naming: .address(address, nameUnknown: given.unknown),
                claim: given.claim,
                category: nil,
                ownerKnown: false
            )
        }
        guard let services = names.services, case let .service(match) = services.lookUp(host.host) else {
            return Destination(naming: .host(host), claim: nil, category: nil, ownerKnown: false)
        }
        return try Destination(recognized: match, host: host, in: services)
    }
}

/// The name that came with a connection: tied to its address or only claimed, or why there is none.
private struct GivenName {
    var bound: Destination.BoundName?
    var claim: Destination.ClaimedName?
    var unknown = UnknownReason.notReported

    init(_ name: FlowFact<ObservedHostName>) throws(InputRefusal) {
        switch name {
        case let .known(name):
            guard let host = HostName(name.name) else { return }
            if NameBinding(name.source) == .bound {
                bound = try Destination.BoundName(host: host, source: name.source)
            } else {
                claim = try Destination.ClaimedName(host: host, source: name.source, mayBeCover: false)
            }
        case let .unknown(code):
            unknown = code.reason ?? .notReported
        }
    }
}

private extension FlowFact<DestinationKey> {
    /// The port of this Mac that a connection reached, or `nil` when it went elsewhere. The far end being known, a key
    /// that is not says that it reached this Mac, by a port that the provider did not say (`DestinationKey.farEnd`).
    var portOfThisMac: Observed<UInt16>? {
        switch self {
        case let .known(key):
            guard key.kind == .thisMac, key.payload.count == 2 else { return nil }
            return .known(UInt16(key.payload[0]) << 8 | UInt16(key.payload[1]))
        case let .unknown(code):
            return .unknown(code.reason ?? .notReported)
        }
    }
}
