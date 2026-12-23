// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

public extension PolicyEvaluator {
    /// What was noticed about a flow, from its key, the table and the facts measured for it (policy-engine §4).
    ///
    /// A signal that cannot be evaluated contributes nothing. The same arguments always give the same signals.
    func signals(for flow: FlowKey, facts: SignalFacts) -> FlowSignals {
        let places = DestinationPlaces(flow.destination, in: table.pool)
        let reading = DestinationReading(flow.destination, places, table: table, index: index)
        return signals(for: flow, facts: facts, reading)
    }
}

extension PolicyEvaluator {
    /// The signals of a flow whose destination was already looked up.
    func signals(for flow: FlowKey, facts: SignalFacts, _ reading: DestinationReading) -> FlowSignals {
        let destination = flow.destination
        let history = history(for: flow)
        let newForActor = newness(of: reading, in: history)
        return FlowSignals(
            autonomy: flow.actor.autonomy,
            newForActor: newForActor,
            newForMac: flow.isBrowsers ? newForActor : newnessForMac(of: reading, newForActor: newForActor),
            historyIsWhole: !table.header.knownShed && !table.header.suffixListNotKnown
                && !flow.actor.isDoubtfulSystem && reading.isRecordable,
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

    /// The signals of a flow as another agent's, in whose session the flow's own was started. The flow is the same;
    /// what has been reached and what is usually uploaded are that agent's.
    func signals(_ own: FlowSignals, asOf agent: ActorRef?, _ reading: DestinationReading) -> FlowSignals {
        let history = history(of: agent)
        let newForActor = newness(of: reading, in: history)
        // The Mac's own record says the same whoever asks. It was not read where the flow's own actor had been there.
        let isMacRead = own.newForActor != .notNew && newForActor != .notNew
        return FlowSignals(
            autonomy: own.autonomy,
            newForActor: newForActor,
            newForMac: isMacRead ? own.newForMac : newnessForMac(of: reading, newForActor: newForActor),
            historyIsWhole: own.historyIsWhole,
            movesDataOut: own.movesDataOut,
            bareAddress: own.bareAddress,
            unrecognized: own.unrecognized,
            sentBytes: own.sentBytes,
            upload: upload(own.sentBytes, newForActor: newForActor, history: history),
            unusualPort: own.unusualPort,
            localDevices: own.localDevices,
            isAway: own.isAway,
            lowering: own.lowering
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
        /// The program is only taken to be macOS, which is at this place if the table names it. It is let off nothing
        /// for what macOS did: all counts as new, and only macOS's usual upload is read, to compare with.
        case guessed(UInt32?)
    }

    /// The history a flow is read by. What a browser reaches is kept nowhere, the Mac's own record included.
    func history(for flow: FlowKey) -> History {
        guard !flow.isBrowsers else { return .notKept }
        guard !flow.actor.isDoubtfulSystem else { return .guessed(table.place(of: .system)) }
        return history(of: flow.actor.reference)
    }

    func history(of actor: ActorRef?) -> History {
        guard let actor else { return .notKept }
        let place = table.place(of: actor)
        switch actor.kind {
        case .agent, .system:
            return place.map(History.kept) ?? .empty
        case .app:
            guard let place, table.hasScope(place) else { return .notKept }
            return .kept(place)
        }
    }

    /// Whether the destination is new for this Mac. What an actor has reached, an app on this Mac has reached, even
    /// where the Mac's own record was left out to fit.
    func newnessForMac(of reading: DestinationReading, newForActor: Newness) -> Newness {
        newForActor == .notNew ? .notNew : newness(of: reading, in: .kept(TableLimits.wholeMac))
    }

    /// Whether the destination is new, read by its bound names alone or, with none, by its address: it is not new only
    /// if every bound name was reached. A claimed name counts in neither direction: the history never takes one, so it
    /// would look new at every visit. A contradicted one that was not reached is new still, wherever the flow goes; one
    /// that was says nothing.
    func newness(of reading: DestinationReading, in history: History) -> Newness {
        guard !reading.isThisMac else { return .notNew }
        guard reading.isKnown || !reading.contradictedNames.isEmpty else { return .notKnown }
        switch history {
        case .notKept: return .notKnown
        case .empty, .guessed: return .new
        case let .kept(owner):
            guard reading.contradictedNames.allSatisfy({ hasReached($0, owner) }) else { return .new }
            guard reading.isKnown else { return .notKnown }
            let isReached = reading.boundNames.isEmpty
                ? reading.address.map { hasReached($0, reading, owner) } ?? false
                : reading.boundNames.allSatisfy { hasReached($0, owner) }
            return isReached ? .notNew : .new
        }
    }

    /// Whether a name was reached. Its own record as an exact host always says so. Otherwise it is read as history is
    /// keyed: by its service or, with none, by a registrable domain above it, but never past a domain many customers
    /// share. While the suffix list is not known only the exact host counts (policy-engine §8.7).
    func hasReached(_ name: DestinationReading.Name, _ owner: UInt32) -> Bool {
        if let whole = name.places.name, table.holds(.host, whole, for: owner) {
            return true
        }
        guard !table.header.suffixListNotKnown else { return false }
        if let found = name.found, !found.isShared {
            return table.holds(.service, table.services[Int(found.service)].key, for: owner)
        }
        return name.places.domains.reversed().prefix { $0 != name.found?.domain }
            .contains { table.holds(.registrableDomain, $0, for: owner) }
    }

    /// Whether an address was reached: the address itself, or the service it belongs to.
    func hasReached(_ address: PolicyAddress, _ reading: DestinationReading, _ owner: UInt32) -> Bool {
        table.holds(address, for: owner) || reading.addressService.map { service in
            table.holds(.service, table.services[Int(service)].key, for: owner)
        } ?? false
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
        guard !reading.isThisMac, reading.services.contains(where: { $0 == nil }) else { return nil }
        return reading.isNamed ? .ownerNotCertain : .noService
    }

    /// An upload counts over the size limit, wherever it goes, and over five times the actor's usual to a destination
    /// new for it.
    func upload(_ sent: Observed<UInt64>, newForActor: Newness, history: History) -> LargeUpload? {
        guard case let .known(bytes) = sent else { return nil }
        let usual = newForActor == .new ? usualUpload(history) : nil
        let isOverUsual = usual.map { usual in
            let (limit, isPastAnyUpload) = usual.bytes.multipliedReportingOverflow(by: SignalLimits.timesUsualUpload)
            return !isPastAnyUpload && bytes > limit
        } ?? false
        let isOverSizeLimit = bytes > SignalLimits.uploadBytes
        guard isOverUsual || isOverSizeLimit else { return nil }
        return LargeUpload(
            bytes: bytes,
            isOverKnownUsual: isOverUsual && usual?.isKnown == true,
            isOverSizeLimit: isOverSizeLimit
        )
    }

    /// What an actor usually uploads, to compare with, and whether that is known of it: macOS's stands in for a program
    /// only taken to be macOS and, where the table left usual uploads out to fit, nothing for an actor with none.
    func usualUpload(_ history: History) -> (bytes: UInt64, isKnown: Bool)? {
        if case let .kept(actor) = history, let bytes = table.usualUpload(of: actor) {
            return (bytes, true)
        }
        if case let .guessed(system?) = history, let bytes = table.usualUpload(of: system) {
            return (bytes, false)
        }
        return table.header.usualUploadsShed ? (0, false) : nil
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
        guard reading.isKnown, !reading.isThisMac else { return nil }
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
