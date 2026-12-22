// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

public extension PolicyEvaluator {
    /// What was noticed about a flow, from its key, the table and the facts measured for it (policy-engine §4).
    ///
    /// A signal that cannot be evaluated contributes nothing. The same arguments always give the same signals.
    func signals(for flow: FlowKey, facts: SignalFacts) -> FlowSignals {
        let destination = flow.destination
        let reading = DestinationReading(destination, table: table, index: index)
        // What a browser reaches is kept nowhere, the Mac's own record included, so neither newness can be told.
        let isBrowsers = flow.historyIsNotKept && flow.actor.reference?.kind.isApp == true
        let history = isBrowsers ? .notKept : history(of: flow.actor)
        let newForActor = newness(of: reading, in: history)
        // What this actor has reached, an app on this Mac has reached, even where the Mac's own record was left out to
        // fit.
        let newForMac = newForActor == .notNew || isBrowsers
            ? newForActor : newness(of: reading, in: .kept(TableLimits.wholeMac))
        return FlowSignals(
            autonomy: flow.actor.autonomy,
            newForActor: newForActor,
            newForMac: newForMac,
            historyIsWhole: !table.header.knownShed && !table.header.suffixListNotKnown,
            movesDataOut: reading.movesDataOut,
            bareAddress: bareAddress(destination, reading),
            unrecognized: unrecognized(reading),
            sentBytes: facts.sentBytes,
            upload: upload(facts.sentBytes, newForActor: newForActor, history: history),
            unusualPort: unusualPort(destination, reading),
            localDevices: localDevices(facts.localDevicesInLastMinute),
            isAway: isAway(facts),
            lowering: lowering(reading)
        )
    }
}

extension FlowActor {
    /// Whether an agent or a bot is behind the flow, or `nil` for any other actor. A program that may be an agent is
    /// not one until the person says so (actors-and-agents §5).
    var autonomy: AgentKind? {
        switch self {
        case let .session(session): session.kind
        case .app, .possibleAgent, .system, .program, .notKnown: nil
        }
    }

    /// The actor the table knows the flow by, or `nil` if nothing can name it. A program that may be an agent is the
    /// app it is.
    var reference: ActorRef? {
        switch self {
        // A session's agent key was checked when the session was made, so this never fails.
        case let .session(session): try? ActorRef.agent(key: session.root.agent)
        case let .app(signature), let .possibleAgent(signature): signature.map(ActorRef.app)
        case .system: .system
        case .program, .notKnown: nil
        }
    }
}

private extension ActorRef.Kind {
    /// Whether the actor is an app, by its signature.
    var isApp: Bool {
        switch self {
        case .app: true
        case .agent, .system: false
        }
    }
}

// MARK: Newness

private extension PolicyEvaluator {
    /// What the table holds of an actor's history.
    enum History {
        /// It is under this place among the actors, or under `TableLimits.wholeMac`.
        case kept(UInt32)
        /// The actor's history is kept, and the table names no such actor: it has reached nothing.
        case empty
        /// The table keeps none for it, so nothing can be said (policy-engine §8.2): an app with no scope, or an actor
        /// nothing names.
        case notKept
    }

    func history(of actor: FlowActor) -> History {
        guard let reference = actor.reference else { return .notKept }
        let place = table.place(of: reference)
        switch reference.kind {
        case .agent, .system:
            return place.map(History.kept) ?? .empty
        case .app:
            guard let place, table.hasScope(place) else { return .notKept }
            return .kept(place)
        }
    }

    /// Whether the destination is new, read by its bound names alone or, with none, by its address: it is not new only
    /// if every bound name was reached. A claimed name never makes it look reached; beside an address with no bound
    /// name, one that was not reached makes it new, since the program says that it goes somewhere else.
    func newness(of reading: DestinationReading, in history: History) -> Newness {
        guard !reading.isThisMac else { return .notNew }
        guard reading.isKnown else { return .notKnown }
        switch history {
        case .notKept: return .notKnown
        case .empty: return .new
        case let .kept(owner):
            let names = reading.boundNames.isEmpty ? reading.claimedNames : reading.boundNames
            let isReached = names.allSatisfy { hasReached($0, owner) }
                && (!reading.boundNames.isEmpty || reading.address.map { hasReached($0, reading, owner) } ?? false)
            return isReached ? .notNew : .new
        }
    }

    /// Whether a name was reached. Its own record as an exact host always says so. Otherwise it is read as history is
    /// keyed: by its service or, with none, by a registrable domain above it, but never past a domain many customers
    /// share. While the suffix list is not known only the exact host counts (policy-engine §8.7).
    func hasReached(_ name: NamePlaces, _ owner: UInt32) -> Bool {
        if let whole = name.name, table.holds(.host, whole, for: owner) {
            return true
        }
        guard !table.header.suffixListNotKnown else { return false }
        let found = table.longestClass(name)
        if let found, !found.isShared {
            return table.holds(.service, table.services[Int(found.service)].key, for: owner)
        }
        return name.domains.reversed().prefix { $0 != found?.domain }
            .contains { table.holds(.registrableDomain, $0, for: owner) }
    }

    /// Whether an address was reached: the address itself, or the service it belongs to.
    func hasReached(_ address: PolicyAddress, _ reading: DestinationReading, _ owner: UInt32) -> Bool {
        table.holds(address, for: owner) || reading.services.contains { service in
            service.map { table.holds(.service, table.services[Int($0)].key, for: owner) } ?? false
        }
    }
}

// MARK: The other signals

private extension PolicyEvaluator {
    /// A name the program claimed is no evidence of where the flow goes, so it does not take the signal away; it only
    /// changes what may be said.
    func bareAddress(_ destination: FlowDestination, _ reading: DestinationReading) -> FlowSignals.BareAddress? {
        guard reading.address != nil, reading.boundNames.isEmpty, !reading.isThisMac else { return nil }
        return destination.claimedNames.isEmpty ? .noName : .onlyClaimedNames
    }

    /// Whether no service can be said to be the destination's owner, and why.
    func unrecognized(_ reading: DestinationReading) -> Unrecognized? {
        guard reading.isKnown, !reading.isThisMac, !reading.isRecognized else { return nil }
        return reading.isNamed ? .ownerNotCertain : .noService
    }

    /// An upload counts over the size limit, wherever it goes, and over five times the actor's usual to a destination
    /// new for it. Where the table left usual uploads out to fit, an actor with none is taken to send nothing usually.
    func upload(_ sent: Observed<UInt64>, newForActor: Newness, history: History) -> LargeUpload? {
        guard case let .known(bytes) = sent else { return nil }
        var isOverKnownUsual = false
        var isOverStandIn = false
        if newForActor == .new {
            if case let .kept(actor) = history, let usual = table.usualUpload(of: actor) {
                let (limit, isPastAnyUpload) = usual.multipliedReportingOverflow(by: SignalLimits.timesUsualUpload)
                isOverKnownUsual = !isPastAnyUpload && bytes > limit
            } else {
                isOverStandIn = table.header.usualUploadsShed && bytes > 0
            }
        }
        let isOverSizeLimit = bytes > SignalLimits.uploadBytes
        guard isOverKnownUsual || isOverStandIn || isOverSizeLimit else { return nil }
        return LargeUpload(bytes: bytes, isOverKnownUsual: isOverKnownUsual, isOverSizeLimit: isOverSizeLimit)
    }

    /// A port other than 80, 443 and those the destination's service uses. An inbound flow's remote port is only the
    /// one the other side was given, so it says nothing; port 0 is no port.
    func unusualPort(_ destination: FlowDestination, _ reading: DestinationReading) -> UInt16? {
        guard let port = destination.port, port != 0, destination.direction != .known(.inbound), !reading.isThisMac,
              port != 80, port != 443
        else { return nil }
        let isServices = reading.isRecognized && reading.services.allSatisfy { service in
            service.map { table.services[Int($0)].ports.contains { $0.contains(port) } } ?? false
        }
        return isServices ? nil : port
    }

    func localDevices(_ count: Observed<Int>) -> Int? {
        guard case let .known(devices) = count, devices >= SignalLimits.localDevices else { return nil }
        return devices
    }

    /// Either fact alone is enough; one that is not known says nothing.
    func isAway(_ facts: SignalFacts) -> Bool {
        if facts.screenIsLocked == .known(true) {
            return true
        }
        guard case let .known(idle) = facts.idleTime else { return false }
        return idle > SignalLimits.idleTime
    }

    /// The score is lowered only where every bound name, or the address, belongs to a service that lowers it. Never for
    /// this Mac itself: a name on a loopback address comes from a hosts file, a local resolver or a proxy, and is no
    /// sign of the service it names.
    func lowering(_ reading: DestinationReading) -> LoweringCategory? {
        guard !reading.isThisMac else { return nil }
        var category: LoweringCategory?
        for service in reading.services {
            guard let service else { return nil }
            let record = table.services[Int(service)]
            guard record.counts(.lowersScore),
                  let found = LoweringCategory(key: table.pool.bytes(Int(record.category)))
            else { return nil }
            category = category ?? found
        }
        return category
    }
}
