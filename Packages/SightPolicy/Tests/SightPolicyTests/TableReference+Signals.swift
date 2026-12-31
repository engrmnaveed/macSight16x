// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy

/// The signals of policy-engine §4 read plainly from a table's records: names as text, addresses as bits, and every
/// record looked at. It uses none of the evaluator's lookups, so the two can be compared.
extension TableReference {
    /// Where a flow goes, as text and bits.
    struct Place {
        let bound: [String]
        let claimed: [String]
        /// The flow's own names where the server name is another, or where the flow was given a second name.
        let contradicted: [String]
        /// The address with an IPv4-mapped one read as IPv4.
        let octets: [UInt8]?
        /// The IPv4 address inside a NAT64 one.
        let carried: [UInt8]?
        let port: UInt16?
        let isThisMac: Bool

        init(_ destination: FlowDestination) {
            func names(_ sources: Set<NameSource>) -> [String] {
                destination.names.filter { sources.contains($0.source) }
                    .compactMap { HostName($0.name) }
                    .map { String(bytes: $0.untrustedBytes, encoding: .ascii) ?? "" }
            }
            claimed = names([.dnsAnswer, .tlsClientHello])
            let asked = Set(names([.tlsClientHello]))
            let isGivenOne = destination.secondNamesLeftOut == 0
            bound = names([.flow]).filter { isGivenOne && (asked.isEmpty || asked == [$0]) }
            contradicted = names([.flow]).filter { !isGivenOne || !asked.isEmpty && asked != [$0] }
            guard case let .known(endpoint) = destination.remote else {
                (octets, carried, port, isThisMac) = (nil, nil, nil, false)
                return
            }
            var bytes = endpoint.address.octets
            if bytes.count == 16, bytes.prefix(12) == [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xFF, 0xFF] {
                bytes = Array(bytes.suffix(4))
            }
            let isNAT64 = bytes.count == 16 && bytes.prefix(12) == [0, 0x64, 0xFF, 0x9B, 0, 0, 0, 0, 0, 0, 0, 0]
            octets = bytes
            carried = isNAT64 ? Array(bytes.suffix(4)) : nil
            port = endpoint.port
            let isLoopback = bytes.count == 4 ? bytes[0] == 127 : bytes == [UInt8](repeating: 0, count: 15) + [1]
            let isUnspecified = bytes.allSatisfy { $0 == 0 }
            isThisMac = isLoopback || isUnspecified && destination.direction == .known(.outbound)
        }
    }

    /// Signals compare plain text and prefix bits. Carve-outs ask about hosts and address ranges.
    struct Class {
        let service: TableService
        let domain: String?
        let host: HostName?
        let isShared: Bool
        let block: TableBlock?
        let range: AddressRange?

        init(_ item: TableClass, in table: DecisionTable) {
            service = table.services[Int(item.service)]
            switch item.pattern {
            case let .name(place, shared):
                let text = CompileCase.text(table, place)
                domain = text
                host = try! DomainName(text).host
                isShared = shared
                block = nil
                range = nil
            case let .block(prefix):
                domain = nil
                host = nil
                isShared = false
                block = prefix
                range = TableReference.range(prefix)
            }
        }
    }

    private static func isUnder(_ name: String, _ domain: String) -> Bool {
        name == domain || name.hasSuffix("." + domain)
    }

    private static func bits(_ octets: [UInt8]) -> [Bool] {
        octets.flatMap { octet in (0 ..< 8).map { octet & (0x80 >> $0) != 0 } }
    }

    private func longestClass(_ name: String) -> Class? {
        readClasses.filter { $0.domain.map { Self.isUnder(name, $0) } ?? false }
            .max { ($0.domain ?? "").count < ($1.domain ?? "").count }
    }

    private func longestBlock(_ octets: [UInt8]) -> Class? {
        readClasses.filter { item in
            guard let block = item.block else { return false }
            let prefix = block.prefix.internetAddress.octets
            return prefix.count == octets.count
                && Self.bits(prefix).prefix(Int(block.length)) == Self.bits(octets).prefix(Int(block.length))
        }.max { ($0.block?.length ?? 0) < ($1.block?.length ?? 0) }
    }

    // MARK: Newness

    /// The actor whose history is read, whether the table keeps one for it, and this Mac for `nil`.
    private func reads(_ actor: FlowActor) -> (actor: ActorRef, isKept: Bool)? {
        switch actor {
        case let .session(session): return try? (.agent(key: session.root.agent), true)
        case .system: return (.system, true)
        case let .app(signature?), let .possibleAgent(signature?):
            let app = ActorRef.app(signature: signature)
            return (app, table.scopes.contains { Self.actor(table, $0.owner) == app })
        case .app, .possibleAgent, .program, .notKnown: return nil
        }
    }

    private func isReached(_ name: String, _ records: Set<KnownRecord>) -> Bool {
        if records.contains(KnownRecord(kind: .host, text: name)) {
            return true
        }
        if table.header.suffixListNotKnown {
            return false
        }
        let longest = longestClass(name)
        if let longest, !longest.isShared {
            return records.contains(KnownRecord(kind: .service, text: CompileCase.text(table, longest.service.key)))
        }
        return records.contains { record in
            record.kind == .registrableDomain && Self.isUnder(name, record.text)
                && record.text.count > (longest?.domain ?? "").count
        }
    }

    /// Whether a place was reached by an actor, or by any app on this Mac for `nil`; `nil` if nothing can say.
    private func isReached(_ place: Place, by actor: ActorRef?) -> Bool? {
        let owner = actor.map { wanted in table.actors.indices.first { Self.actor(table, UInt32($0)) == wanted } }
        if let owner, owner == nil {
            return false
        }
        let records = knownRecords(of: actor)
        if !(place.bound + place.contradicted).allSatisfy({ isReached($0, records) }) {
            return false
        }
        if !place.bound.isEmpty {
            return true
        }
        guard let octets = place.octets else { return nil }
        let ownerPlace = owner.flatMap(\.self).map { UInt32($0) } ?? TableLimits.wholeMac
        if table.knownAddresses.contains(where: {
            $0.actor == ownerPlace && $0.address.internetAddress.octets == octets
        }) {
            return true
        }
        guard !table.header.suffixListNotKnown, let service = longestBlock(octets)?.service else { return false }
        return records.contains(KnownRecord(kind: .service, text: CompileCase.text(table, service.key)))
    }

    /// Whether the program is macOS only by weak evidence: then nothing was reached by it.
    private static func isGuessed(_ actor: FlowActor) -> Bool {
        switch actor {
        case .system(strength: .observed): false
        case .system: true
        default: false
        }
    }

    private func newness(_ place: Place, _ flow: FlowKey) -> (forActor: Newness, forMac: Newness) {
        let actor = flow.actor
        if place.isThisMac {
            return (.notNew, .notNew)
        }
        if place.bound.isEmpty, place.contradicted.isEmpty, place.octets == nil {
            return (.notKnown, .notKnown)
        }
        switch actor {
        case .app(signature: .some), .possibleAgent(signature: .some):
            // A browser: what it reaches is kept nowhere.
            if flow.historyIsNotKept {
                return (.notKnown, .notKnown)
            }
        default: break
        }
        func read(_ actor: ActorRef?) -> Newness {
            isReached(place, by: actor).map { $0 ? .notNew : .new } ?? .notKnown
        }
        var forActor = Newness.notKnown
        if Self.isGuessed(actor) {
            forActor = .new
        } else if let reader = reads(actor), reader.isKept {
            forActor = read(reader.actor)
        }
        return (forActor, forActor == .notNew ? .notNew : read(nil))
    }

    // MARK: Signals

    /// The class of what the flow is read by, its bound names or with none the address, and then of each contradicted
    /// name.
    private func shownClasses(_ place: Place) -> [Class?] {
        let evidence = place.bound.isEmpty
            ? [place.octets].compactMap(\.self).map(longestBlock) : place.bound.map(longestClass)
        return evidence + place.contradicted.map(longestClass)
    }

    /// The service of each of those: a shared domain, and any class while the suffix list is not known, is no service
    /// here.
    private func ownServices(_ place: Place) -> [TableService?] {
        shownClasses(place).map { shown in
            guard let shown, !shown.isShared, !table.header.suffixListNotKnown else { return nil }
            return shown.service
        }
    }

    /// Why the destination is not recognized, or `nil` if it is or nothing can be said of it.
    private func unrecognized(_ place: Place, _ own: [TableService?]) -> Unrecognized? {
        guard !place.isThisMac, own.contains(where: { $0 == nil }) else { return nil }
        return shownClasses(place).allSatisfy { $0 == nil } ? .noService : .ownerNotCertain
    }

    /// The category every one of the services lowers the score by, or `nil` if one does not or there is none.
    private func lowering(_ own: [TableService?]) -> LoweringCategory? {
        let categories: [LoweringCategory?] = own.map { service in
            guard let service, service.scoring & 2 != 0 else { return nil }
            return switch CompileCase.text(table, service.category) {
            case "model-providers": .modelProvider
            case "code-hosting": .codeHosting
            case "package-registries": .packageRegistry
            default: nil
            }
        }
        return categories.allSatisfy { $0 != nil } ? categories.first.flatMap(\.self) : nil
    }

    private func unusualPort(_ place: Place, _ destination: FlowDestination, _ own: [TableService?]) -> UInt16? {
        let isOwn = !own.isEmpty && own.allSatisfy { service in
            place.port.map { port in service?.ports.contains { $0.contains(port) } ?? false } ?? false
        }
        guard let port = place.port, ![0, 80, 443].contains(port), !place.isThisMac, !isOwn,
              destination.direction != .known(.inbound)
        else { return nil }
        return port
    }

    private func upload(_ facts: SignalFacts, _ actor: FlowActor, isNew: Bool) -> LargeUpload? {
        guard case let .known(bytes) = facts.sentBytes else { return nil }
        let usual = reads(actor).flatMap { read in
            table.usualUpload.first { Self.actor(table, $0.actor) == read.actor }?.bytes
        }
        // Compared by dividing, so that nothing overflows: more than five times is past the quotient, or at it with
        // something over.
        let isOverUsual = isNew && usual.map { bytes / 5 > $0 || bytes / 5 == $0 && bytes % 5 > 0 } ?? false
        let isOverNothing = isNew && usual == nil && table.header.usualUploadsShed && bytes > 0
        guard isOverUsual || isOverNothing || bytes > 10_000_000 else { return nil }
        return LargeUpload(
            bytes: bytes,
            isOverKnownUsual: isOverUsual && !Self.isGuessed(actor),
            isOverSizeLimit: bytes > 10_000_000
        )
    }

    private func isAway(_ facts: SignalFacts) -> Bool {
        var isIdle = false
        if case let .known(idle) = facts.idleTime {
            isIdle = idle > .seconds(600)
        }
        return facts.screenIsLocked == .known(true) || isIdle
    }

    /// The signals of a flow, as policy-engine §4 states them.
    func signals(for flow: FlowKey, facts: SignalFacts) -> FlowSignals {
        let place = Place(flow.destination)
        let own = ownServices(place)
        let anything = (place.bound + place.claimed + place.contradicted).compactMap { longestClass($0)?.service }
            + [place.octets, place.carried].compactMap(\.self).compactMap { longestBlock($0)?.service }
        let newness = newness(place, flow)

        var bareAddress: FlowSignals.BareAddress?
        if place.octets != nil, place.bound.isEmpty, !place.isThisMac {
            bareAddress = (place.claimed + place.contradicted).isEmpty ? .noName : .onlyClaimedNames
        }

        var autonomy: FlowActor.AgentKind?
        if case let .session(session) = flow.actor {
            autonomy = session.kind
        }
        var devices: Int?
        if case let .known(count) = facts.localDevicesInLastMinute, count >= 10 {
            devices = count
        }
        return FlowSignals(
            autonomy: autonomy,
            newForActor: newness.forActor,
            newForMac: newness.forMac,
            // Left out to fit, there and not read, or of a name too long to be kept.
            historyIsWhole: ![
                table.header.knownShed, table.header.suffixListNotKnown, Self.isGuessed(flow.actor),
                (place.bound + place.contradicted).contains { $0.split(separator: ".").count > 16 },
            ].contains(true),
            movesDataOut: anything.contains { $0.scoring & 1 != 0 },
            bareAddress: bareAddress,
            unrecognized: unrecognized(place, own),
            sentBytes: facts.sentBytes,
            upload: upload(facts, flow.actor, isNew: newness.forActor == .new),
            unusualPort: unusualPort(place, flow.destination, own),
            localDevices: devices,
            isAway: isAway(facts),
            // Never by a contradicted name alone.
            lowering: place.isThisMac || place.bound.isEmpty && place.octets == nil ? nil : lowering(own)
        )
    }
}
