// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet

// What the compiler collects before the string pool and the actors are numbered: records that name strings and
// actors by their bytes. `TableBuilder` turns them into the table's records.

/// An actor by its bytes.
enum ActorName: Hashable {
    case agent([UInt8])
    case app(team: [UInt8], identifier: [UInt8])
    case system

    init(_ actor: ActorRef) {
        switch actor.kind {
        case let .agent(key): self = .agent(Array(key.rawValue.utf8))
        case let .app(signature):
            self = .app(team: Array(signature.team.utf8), identifier: Array(signature.signingIdentifier.utf8))
        case .system: self = .system
        }
    }

    init(agent: AgentKey) {
        self = .agent(Array(agent.rawValue.utf8))
    }

    var strings: [TableString] {
        switch self {
        case let .agent(key): [TableString(kind: .agentKey, bytes: key)]
        case let .app(team, identifier):
            [TableString(kind: .team, bytes: team), TableString(kind: .signingIdentifier, bytes: identifier)]
        case .system: []
        }
    }

    /// The actor's kind as `TableActor` numbers it.
    var kindCode: UInt8 {
        switch self {
        case .agent: TableActor.Kind.agent.rawValue
        case .app: TableActor.Kind.app.rawValue
        case .system: TableActor.Kind.system.rawValue
        }
    }

    /// The actor as bytes that order as the table orders actors: its kind, then each of its strings ended by a zero
    /// byte, which no string holds, so that a string comes before any longer one it starts.
    var orderBytes: [UInt8] {
        [kindCode] + strings.flatMap { $0.bytes + [0] }
    }

    /// Whether this actor comes before another in the table's order: by kind, then by its strings in the pool's
    /// order, which is the order of their bytes.
    func precedes(_ other: ActorName) -> Bool {
        orderBytes.lexicographicallyPrecedes(other.orderBytes)
    }
}

/// A session by its agent's bytes, its process and the rule that recognized it.
struct RootName: Hashable {
    let agent: [UInt8]
    let process: ProcessKey
    let rule: MatchRule

    init(_ root: SessionRoot) {
        agent = Array(root.agent.rawValue.utf8)
        process = root.process
        rule = root.rule
    }

    init(agent: [UInt8], process: ProcessKey, rule: MatchRule) {
        self.agent = agent
        self.process = process
        self.rule = rule
    }
}

/// An entry before strings are numbered. A name is held as the pool holds it (labels reversed), made once.
struct EntryName: Hashable {
    enum Target: Hashable {
        case name(TableString, TableNameEntry.Kind)
        case block(TableBlock)
        case group(TableGroupEntry.Kind, TableString?)
    }

    let target: Target
    let terms: TableEntryTerms

    /// The string the entry names, if any.
    var string: TableString? {
        switch target {
        case let .name(name, _): name
        case .block: nil
        case let .group(_, key): key
        }
    }
}

struct ScopeName {
    let id: UUID
    let owner: ActorName
    let project: UUID?
    let fromRegistry: Bool
    let onNew: OnNew
    let preset: PresetKey
    /// Never, Always ask, May reach.
    let lists: [[EntryName]]
}

enum SubjectName {
    case session(RootName)
    case agentInProject([UInt8], UUID)
    case actor(ActorName)
    case everyone

    var actor: ActorName? {
        switch self {
        case let .session(root): .agent(root.agent)
        case let .agentInProject(agent, _): .agent(agent)
        case let .actor(actor): actor
        case .everyone: nil
        }
    }
}

struct RuleName {
    let id: UUID
    let subject: SubjectName
    let verdict: Verdict
    let target: TableTarget
    let entries: [EntryName]
}

struct GrantName {
    enum Subject {
        case session(RootName)
        case actor(ActorName)

        var actor: ActorName {
            switch self {
            case let .session(root): .agent(root.agent)
            case let .actor(actor): actor
            }
        }
    }

    enum Destination {
        /// A host, as the pool holds its name.
        case host(TableString)
        case address(PolicyAddress)
    }

    let id: UUID
    let subject: Subject
    let kind: Grant.Kind
    let destination: Destination
    let issued: PolicyTime
    let expires: PolicyTime
}

struct ServiceName {
    let key: TableString
    let category: TableString
    let scoring: UInt8
    let ports: [PortRange]
}

struct ClassName {
    enum Pattern {
        /// A domain, as the pool holds its name.
        case name(TableString, shared: Bool)
        case block(TableBlock)
    }

    let pattern: Pattern
    let service: TableString
}

struct SessionName: Hashable {
    let root: RootName
    let kind: FlowActor.AgentKind
    let project: UUID?
    let outer: [RootName]
    let leftOut: UInt32
    let isComplete: Bool

    /// The actors the session's record names: its agent and the agent of each session it was started inside.
    var actors: [ActorName] {
        [.agent(root.agent)] + outer.map { .agent($0.agent) }
    }

    /// Where the session comes in the order sessions are kept in when some must be left out: the table's order of
    /// its root (agent, pid, start time, rule), as bytes. Sessions are left out from the end of it.
    var keepKey: [UInt8] {
        func bytes(_ word: UInt64) -> [UInt8] {
            (0 ..< 8).map { UInt8(truncatingIfNeeded: word >> UInt64(56 - 8 * $0)) }
        }
        return ActorName.agent(root.agent).orderBytes + bytes(TableOrder.word(root.process.pid))
            + bytes(TableOrder.word(root.process.startMicroseconds)) + [root.rule.tableCode]
    }
}

struct KnownName: Hashable {
    /// A service's key, or a name as the pool holds it (labels reversed), made once.
    enum Destination: Hashable {
        case service(TableString)
        case registrableDomain(TableString)
        case host(TableString)
        case address(PolicyAddress)

        var string: TableString? {
            switch self {
            case let .service(string), let .registrableDomain(string), let .host(string): string
            case .address: nil
            }
        }

        /// Where the kind comes in the order history is kept in: services first, then registrable domains, exact
        /// hosts and addresses, so that what covers the fewest destinations is left out first.
        var keepRank: Int {
            switch self {
            case .service: 0
            case .registrableDomain: 1
            case .host: 2
            case .address: 3
            }
        }
    }

    /// `nil` for this Mac as a whole.
    let actor: ActorName?
    let destination: Destination

    /// The section the record goes in.
    var section: TableSection {
        if case .address = destination {
            .knownAddresses
        } else {
            .knownNames
        }
    }

    /// Where the record comes in the order history is kept in (policy-engine §8.2): by kind, then by actor in the
    /// table's order with this Mac last, then by value. History is left out from the end of this order. Worked out
    /// once per record, so that sorting compares bytes and allocates nothing.
    var keepKey: KeepKey {
        let value: [UInt8] = switch destination {
        case let .address(address):
            [address.family.tableCode] + (0 ..< 16).map { index in
                let word = index < 8 ? address.high : address.low
                return UInt8(truncatingIfNeeded: word >> UInt64(56 - 8 * (index % 8)))
            }
        default:
            destination.string.map { [$0.kind.rawValue] + $0.bytes } ?? []
        }
        return KeepKey(rank: destination.keepRank, owner: actor?.orderBytes ?? [0xFF], value: value)
    }

    /// Whether this record is kept before another when history is left out to fit.
    func keptBefore(_ other: KnownName) -> Bool {
        keepKey < other.keepKey
    }
}

/// The order history is kept in, as bytes compared in turn.
struct KeepKey: Comparable {
    let rank: Int
    let owner: [UInt8]
    let value: [UInt8]

    static func < (lhs: KeepKey, rhs: KeepKey) -> Bool {
        if lhs.rank != rhs.rank {
            return lhs.rank < rhs.rank
        }
        if lhs.owner != rhs.owner {
            return lhs.owner.lexicographicallyPrecedes(rhs.owner)
        }
        return lhs.value.lexicographicallyPrecedes(rhs.value)
    }
}

// MARK: From the model

extension SubjectName {
    init(_ subject: RuleSubject) {
        switch subject.kind {
        case let .session(root): self = .session(RootName(root))
        case let .agentInProject(agent, project): self = .agentInProject(Array(agent.rawValue.utf8), project.rawValue)
        case let .actor(actor): self = .actor(ActorName(actor))
        case .everyone: self = .everyone
        }
    }
}

extension GrantName {
    init(_ grant: Grant) {
        id = grant.id.rawValue
        subject = switch grant.subject.kind {
        case let .session(root): .session(RootName(root))
        case let .actor(actor): .actor(ActorName(actor))
        }
        kind = grant.kind
        destination = switch grant.destination {
        case let .host(name): .host(TableString(name: name.host))
        case let .address(address): .address(PolicyAddress(address))
        }
        issued = grant.issued
        expires = grant.expires
    }
}

extension SessionName {
    /// The session as the table holds it, its chain in the one form the decoder takes. The chain comes from
    /// observing, so nothing in it refuses a compile (policy-engine §8.2):
    /// - an enclosing session that is the session itself, or one listed again, is dropped and counted as left out,
    ///   and the chain is then not complete;
    /// - past the most a chain lists, the outermost is kept with the nearest ones and the rest counted as left out,
    ///   as `SessionChain` does;
    /// - a negative count left out is no count: the chain is then not complete;
    /// - sessions left out while fewer than the most are listed, as a chain cut short when a process came back to an
    ///   agent it ran before says, is held as not complete with none left out;
    /// - a count that no `Int` holds, which no real chain gives, is held at the most the record's field holds, and the
    ///   chain is not complete. The compile never traps for what a chain says.
    ///
    /// Each leaves the bounds not fully known, the stricter case for the evaluator.
    init(_ session: FlowSession) {
        root = RootName(session.root)
        kind = session.kind
        if case let .known(known) = session.project {
            project = known.rawValue
        } else {
            project = nil
        }
        var outer: [RootName] = []
        var dropped = 0
        for enclosing in session.chain.sessions.map(RootName.init) {
            if enclosing == root || outer.contains(enclosing) {
                dropped += 1
            } else {
                outer.append(enclosing)
            }
        }
        let limit = TableLimits.sessionsInChain
        var leftOut = max(0, session.chain.leftOut)
        var isComplete = session.chain.isComplete && dropped == 0 && session.chain.leftOut >= 0
        // Adds to the count and never traps: a sum an `Int` cannot hold stays at the most it holds, and the chain is
        // then not complete. The field takes less still, which `UInt32(clamping:)` below holds it to.
        func add(_ sessions: Int) {
            let (sum, overflow) = leftOut.addingReportingOverflow(sessions)
            leftOut = overflow ? .max : sum
            isComplete = isComplete && !overflow
        }
        add(dropped)
        if outer.count > limit {
            add(outer.count - limit)
            outer.removeSubrange(1 ..< 1 + outer.count - limit)
        }
        if leftOut > 0, outer.count < limit {
            leftOut = 0
            isComplete = false
        }
        self.outer = outer
        self.leftOut = UInt32(clamping: leftOut)
        self.isComplete = isComplete
    }
}
