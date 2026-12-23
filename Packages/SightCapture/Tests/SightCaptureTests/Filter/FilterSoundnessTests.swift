// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import SightNet
import Testing

/// "Not known" is honest: whatever is hidden from a record, a filter that still answers yes or no gives the answer it
/// gives to the whole record. And on a whole record it answers as a plain reading of the filter does.
@Suite(.timeLimit(.minutes(3))) // limit: it only computes, so past this an input ran away
struct FilterSoundnessTests {
    static let seeds: Range<UInt64> = 0 ..< 60000

    @Test func `a hidden fact never changes an answer, only withholds it`() {
        var counts = FilterCount()
        for seed in Self.seeds {
            var world = SmallWorld(random: SeededGenerator(state: seed))
            let node = world.node(depth: 0)
            let evaluator = FilterEvaluator(Filter(subject: .connections, root: node))
            let whole = world.packetLike()
            let truth = evaluator.answer(for: whole)
            #expect(truth == FilterAnswer(PlainReading.holds(node, whole)), "seed \(seed)")
            let part = world.hidingSome(of: whole)
            let found = evaluator.answer(for: part)
            #expect(found == .notKnown || found == truth, "seed \(seed)")
            counts.add(found)
        }
        // Each answer is common, so the property is not kept by never answering.
        #expect(counts.matching > 8000)
        #expect(counts.notMatching > 8000)
        #expect(counts.notKnown > 8000)
    }
}

/// A record whose every fact can be set, a connection's and the protocols of a packet.
struct SettableRecord: FilterFacts {
    var actor: Observed<FilterActorNames>
    var processName: Observed<ObservedString>
    var pid: Observed<Int32>
    var session: Observed<ObservedString?>
    var hostName: Observed<ObservedString>
    var farAddress: Observed<FilterFarEnd<InternetAddress>?>
    var farPort: Observed<FilterFarEnd<UInt16>?>
    var direction: Observed<Direction>
    var protocols: [FilterProtocol: Bool]
    var connection: FilterConnection

    func uses(_ value: FilterProtocol) -> Observed<Bool> {
        protocols[value].map { .known($0) } ?? .unknown(.notReported)
    }

    var kind: FilterRecordKind {
        .connection(connection)
    }
}

/// Makes filters and records out of few names, addresses and numbers, so that a term often fits.
struct SmallWorld {
    var random: SeededGenerator

    static let hosts = ["a.example", "b.example", "a.b.example", "A.example.", "ab", "a b"]
    static let ports: [UInt16] = [0, 1, 443, 65535]
    static let versions: [TLSProtocolVersion?] = [nil, .ssl30, .tls12, .tls13]

    static func address(_ value: Int) -> InternetAddress {
        switch value % 4 {
        case 0: .ipv4(203, 0, 113, UInt8(value % 8))
        case 1: .ipv4(198, 51, 100, 1)
        case 2: .ipv6(high: 0, low: 0xFFFF_CB00_7100 + UInt64(value % 8))
        default: .ipv6(high: 0x2001_0DB8_0000_0000, low: UInt64(value % 8))
        }
    }

    mutating func word(atLeast: Int = 0) -> String {
        (0 ..< atLeast + random.below(4)).map { _ in random.pick(["a", "b", "A"]) }.joined()
    }

    // MARK: Filters

    mutating func node(depth: Int) -> FilterNode {
        guard depth < 3 else { return .term(term()) }
        switch random.below(6) {
        case 0: return .not(node(depth: depth + 1))
        case 1: return .all((0 ..< 2 + random.below(2)).map { _ in node(depth: depth + 1) })
        case 2: return .any((0 ..< 2 + random.below(2)).map { _ in node(depth: depth + 1) })
        default: return .term(term())
        }
    }

    mutating func textValue() -> FilterText {
        switch random.below(3) {
        case 0: .exact(scalars(word(atLeast: 1)))
        case 1: .folded(scalars(word(atLeast: 1)))
        default: .pattern([scalars(word()), scalars(word(atLeast: 1))] + (random.chance(50) ? [[]] : []))
        }
    }

    mutating func host() -> FilterHost {
        let name = random.pick(Self.hosts)
        guard let host = HostName(ObservedString(name)), random.chance(70) else { return .quoted(scalars(name)) }
        return random.chance(50) ? .name(host) : .domain(host)
    }

    mutating func prefix() -> AddressPrefix {
        let address = Self.address(random.below(32))
        let width: UInt8 = address.family == .ipv4 ? 32 : 128
        return AddressPrefix(address: address, length: width)!
    }

    mutating func compared(_ value: UInt64) -> FilterComparison<UInt64> {
        FilterComparison(random.pick(FilterRelation.allCases), value)
    }

    /// The keys a connection has, for `has:`.
    static let connectionKeys = FilterKey.allCases.filter { $0 != .has && $0.subjects.contains(.connections) }

    // One flat case for each kind of term.
    // swiftlint:disable:next cyclomatic_complexity
    mutating func term() -> FilterTerm {
        switch random.below(20) {
        case 0: .text(random.chance(50) ? .exact(scalars(word(atLeast: 1))) : .folded(scalars(word(atLeast: 1))))
        case 1: .actor(textValue())
        case 2: .process(textValue())
        case 3: .session(textValue())
        case 4: .rule(textValue())
        case 5, 6: .host(host())
        case 7: .address(prefix())
        case 8: .port(FilterComparison(random.pick(FilterRelation.allCases), random.pick(Self.ports)))
        case 9: .pid(Int32(1 + random.below(2)))
        case 10: .direction(random.pick(Direction.allCases))
        case 11: .protocol(random.pick(FilterProtocol.allCases))
        case 12:
            .tls(random.chance(30) ? .notUsed : .version(FilterComparison(
                random.pick(FilterRelation.allCases), random.pick(FilterTLSVersion.allCases)
            )))
        case 13: .verdict(random.pick(FilterVerdict.allCases))
        case 14: .sent(compared(UInt64(random.below(4))))
        case 15: .received(compared(UInt64(random.below(4))))
        case 16: .bytes(compared(UInt64(random.below(6))))
        case 17, 18: .has(random.pick(Self.connectionKeys))
        default: .duration(compared(UInt64(random.below(4)) * 1000))
        }
    }

    // MARK: Records

    /// A record with every fact known.
    mutating func packetLike() -> SettableRecord {
        var connection = SampleConnection.facts()
        connection.tls = .known(random.pick(Self.versions))
        connection.verdict = .known(random.pick(FilterVerdict.allCases))
        connection.rule = .known(random.chance(20) ? nil : ObservedString(word()))
        connection.sent = .known(FilterMeasure(exactly: UInt64(random.below(4))))
        connection.received = .known(FilterMeasure(exactly: UInt64(random.below(3))))
        connection.duration = .known(FilterMeasure(exactly: UInt64(random.below(4)) * 1000))
        let hasEnds = random.chance(90)
        return SettableRecord(
            actor: .known(names(word(), random.chance(50) ? word(atLeast: 1) : nil)),
            processName: .known(ObservedString(word())),
            pid: .known(Int32(1 + random.below(2))),
            session: .known(random.chance(20) ? nil : ObservedString(word())),
            hostName: .known(ObservedString(random.pick(Self.hosts))),
            farAddress: .known(hasEnds ? .one(Self.address(random.below(32))) : nil),
            farPort: .known(hasEnds ? .one(random.pick(Self.ports)) : nil),
            direction: .known(random.pick(Direction.allCases)),
            protocols: Dictionary(uniqueKeysWithValues: FilterProtocol.allCases.map { ($0, random.chance(40)) }),
            connection: connection
        )
    }

    /// The same record with some facts not known, some names cut, some amounts only bounded and some ends either way
    /// round.
    mutating func hidingSome(of whole: SettableRecord) -> SettableRecord {
        var part = whole
        part.actor = hidden(whole.actor) { world, value in
            FilterActorNames(
                shown: world.shortened(value.shown), identifier: value.identifier.map { world.shortened($0) }
            )
        }
        part.processName = hidden(whole.processName) { $0.shortened($1) }
        part.pid = hidden(whole.pid) { $1 }
        part.session = hidden(whole.session) { world, value in value.map { world.shortened($0) } }
        part.hostName = hidden(whole.hostName) { $0.shortened($1) }
        part.farAddress = hidden(whole.farAddress) { world, value in
            let other = Self.address(world.random.below(32))
            return value.map { world.eitherWay($0, other) }
        }
        part.farPort = hidden(whole.farPort) { world, value in
            let other = world.random.pick(Self.ports)
            return value.map { world.eitherWay($0, other) }
        }
        part.direction = hidden(whole.direction) { $1 }
        part.protocols = whole.protocols.filter { _ in random.chance(60) }
        part.connection.tls = hidden(whole.connection.tls) { $1 }
        part.connection.verdict = hidden(whole.connection.verdict) { $1 }
        part.connection.rule = hidden(whole.connection.rule) { world, value in value.map { world.shortened($0) } }
        part.connection.sent = hidden(whole.connection.sent) { $0.bounded($1) }
        part.connection.received = hidden(whole.connection.received) { $0.bounded($1) }
        part.connection.duration = hidden(whole.connection.duration) { $0.bounded($1) }
        return part
    }

    /// Half the time the fact as it is, else not known at all or known in part.
    private mutating func hidden<Value>(
        _ fact: Observed<Value>,
        inPart: (inout SmallWorld, Value) -> Value
    ) -> Observed<Value> {
        switch random.below(4) {
        case 0: .unknown(random.pick(UnknownReason.allCases))
        case 1: fact.map { inPart(&self, $0) }
        default: fact
        }
    }

    /// A first part of the name, marked as cut. An empty name has none.
    private mutating func shortened(_ name: ObservedString) -> ObservedString {
        let all = scalars(name.untrusted)
        guard !all.isEmpty else { return name }
        return cut(text(all.prefix(random.below(all.count))))
    }

    private mutating func eitherWay<Value>(_ end: FilterFarEnd<Value>, _ other: Value) -> FilterFarEnd<Value> {
        guard case let .one(value) = end else { return end }
        return random.chance(50) ? .either(value, other) : .either(other, value)
    }

    private mutating func bounded(_ measure: FilterMeasure) -> FilterMeasure {
        let least = measure.least - min(measure.least, UInt64(random.below(3)))
        return random.chance(50) ? FilterMeasure(atLeast: least)
            : FilterMeasure(from: least, to: measure.least + UInt64(random.below(3)))!
    }
}

/// What a filter says of a record whose every fact is known, read plainly: true or false, by code that shares nothing
/// with the evaluator but the types.
enum PlainReading {
    static func holds(_ node: FilterNode, _ record: SettableRecord) -> Bool {
        switch node {
        case let .term(term): holds(term, record)
        case let .not(part): !holds(part, record)
        case let .all(parts): parts.allSatisfy { holds($0, record) }
        case let .any(parts): parts.contains { holds($0, record) }
        }
    }

    private static func value<Value>(_ fact: Observed<Value>) -> Value {
        guard case let .known(value) = fact else { preconditionFailure("the fact is known here") }
        return value
    }

    private static func fits(_ text: FilterText, _ name: ObservedString?, anywhere: Bool = false) -> Bool {
        guard let name else { return false }
        let found = Array(name.untrusted.unicodeScalars)
        let around: [[Unicode.Scalar]] = anywhere ? [[]] : []
        switch text {
        case let .exact(wanted):
            guard anywhere else { return found == wanted }
            return found.indices.contains { found[$0...].starts(with: wanted) }
        case let .folded(wanted): return FilterTextMatcherTests.reference(around + [wanted] + around, found)
        case let .pattern(pieces): return FilterTextMatcherTests.reference(around + pieces + around, found)
        }
    }

    private static func compare<Value: Comparable>(_ relation: FilterRelation, _ found: Value, _ asked: Value) -> Bool {
        switch relation {
        case .equal: found == asked
        case .less: found < asked
        case .lessOrEqual: found <= asked
        case .greater: found > asked
        case .greaterOrEqual: found >= asked
        }
    }

    private static func compare(_ comparison: FilterComparison<UInt64>, _ fact: Observed<FilterMeasure>) -> Bool {
        compare(comparison.relation, value(fact).least, comparison.value)
    }

    private static func fits(_ host: FilterHost, _ name: ObservedString) -> Bool {
        /// The names of the small world, as the host rule reads them.
        func read(_ text: String) -> String {
            text.lowercased().hasSuffix(".") ? String(text.lowercased().dropLast()) : text.lowercased()
        }
        let found = read(name.untrusted)
        switch host {
        case let .name(wanted): return found == wanted.untrusted
        case let .domain(wanted): return found == wanted.untrusted || found.hasSuffix("." + wanted.untrusted)
        case let .quoted(wanted): return found == read(text(wanted))
        }
    }

    private static func fits(_ prefix: AddressPrefix, _ end: FilterFarEnd<InternetAddress>?) -> Bool {
        guard case let .one(address)? = end else { return false }
        // The small world's prefixes are whole addresses, some of them written as IPv4-mapped.
        return address.ipv4MappedAsIPv4 == prefix.address.ipv4MappedAsIPv4
    }

    // One flat case for each kind of term.
    // swiftlint:disable:next cyclomatic_complexity
    private static func holds(_ term: FilterTerm, _ record: SettableRecord) -> Bool {
        let connection = record.connection
        switch term {
        case let .text(text):
            let actor = value(record.actor)
            return [
                actor.shown, actor.identifier, value(record.processName), value(record.session),
                value(record.hostName),
            ].contains { fits(text, $0, anywhere: true) }
        case let .actor(text):
            let actor = value(record.actor)
            return fits(text, actor.shown) || fits(text, actor.identifier)
        case let .process(text): return fits(text, value(record.processName))
        case let .session(text): return fits(text, value(record.session))
        case let .rule(text): return fits(text, value(connection.rule))
        case let .host(host): return fits(host, value(record.hostName))
        case let .address(prefix): return fits(prefix, value(record.farAddress))
        case let .port(comparison):
            guard case let .one(port)? = value(record.farPort) else { return false }
            return compare(comparison.relation, port, comparison.value)
        case let .pid(pid): return value(record.pid) == pid
        case let .direction(direction): return value(record.direction) == direction
        case let .protocol(asked): return record.protocols[asked]!
        case .tls(.notUsed): return value(connection.tls) == nil
        case let .tls(.version(comparison)):
            guard let version = value(connection.tls) else { return false }
            return compare(comparison.relation, version, comparison.value.protocolVersion)
        case let .verdict(asked):
            let seen = value(connection.verdict)
            return seen == asked || (asked == .stopped && seen == .stoppedByYou)
        case let .sent(comparison): return compare(comparison, connection.sent)
        case let .received(comparison): return compare(comparison, connection.received)
        case let .bytes(comparison):
            let sum = value(connection.sent).least + value(connection.received).least
            return compare(comparison.relation, sum, comparison.value)
        case let .duration(comparison): return compare(comparison, connection.duration)
        case let .has(key): return has(key, record)
        case .length: preconditionFailure("the small world makes no such term")
        }
    }

    /// Every record has the rest: who made it, its amounts, its name, and which way it went.
    private static func has(_ key: FilterKey, _ record: SettableRecord) -> Bool {
        switch key {
        case .session: value(record.session) != nil
        case .address: value(record.farAddress) != nil
        case .port: value(record.farPort) != nil
        case .protocol: record.protocols.values.contains(true)
        case .tls: value(record.connection.tls) != nil
        case .rule: value(record.connection.rule) != nil
        default: true
        }
    }
}
