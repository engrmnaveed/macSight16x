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
}

/// An entry before strings are numbered.
struct EntryName: Hashable {
    enum Target: Hashable {
        case name(HostName, TableNameEntry.Kind)
        case block(TableBlock)
        case group(TableGroupEntry.Kind, TableString?)
    }

    let target: Target
    let terms: TableEntryTerms

    /// The string the entry names, if any.
    var string: TableString? {
        switch target {
        case let .name(name, _): TableString(name: name)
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
        case host(HostName)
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
        case name(HostName, shared: Bool)
        case block(TableBlock)
    }

    let pattern: Pattern
    let service: TableString
}

struct SessionName {
    let root: RootName
    let kind: FlowActor.AgentKind
    let project: UUID?
    let outer: [RootName]
    let leftOut: UInt32
    let isComplete: Bool
}

struct KnownName: Hashable {
    enum Destination: Hashable {
        case service(TableString)
        case name(HostName)
        case address(PolicyAddress)

        var string: TableString? {
            switch self {
            case let .service(key): key
            case let .name(name): TableString(name: name)
            case .address: nil
            }
        }
    }

    /// `nil` for this Mac as a whole.
    let actor: ActorName?
    let destination: Destination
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
        case let .host(name): .host(name.host)
        case let .address(address): .address(PolicyAddress(address))
        }
        issued = grant.issued
        expires = grant.expires
    }
}

extension SessionName {
    /// The session as the table holds it. The compiler has already refused a chain longer than the table holds or a
    /// negative count left out.
    init(_ session: FlowSession) {
        root = RootName(session.root)
        kind = session.kind
        if case let .known(known) = session.project {
            project = known.rawValue
        } else {
            project = nil
        }
        outer = session.chain.sessions.map(RootName.init)
        leftOut = UInt32(clamping: session.chain.leftOut)
        isComplete = session.chain.isComplete
    }
}

extension KnownName.Destination {
    init(_ destination: KnownDestination) {
        switch destination {
        case let .service(key): self = .service(TableString(kind: .serviceKey, text: key.rawValue))
        case let .name(name): self = .name(name)
        case let .address(address): self = .address(PolicyAddress(address))
        }
    }
}

extension TableBuilder {
    /// Adds what each actor and this Mac have already reached, and each actor's usual upload.
    mutating func add(_ history: DestinationHistory) {
        for (actor, destinations) in history.byActor {
            known.formUnion(destinations.map { KnownName(actor: ActorName(actor), destination: .init($0)) })
        }
        known.formUnion(history.onThisMac.map { KnownName(actor: nil, destination: .init($0)) })
        for (actor, bytes) in history.usualUpload {
            usualUpload[ActorName(actor)] = bytes
        }
    }
}
