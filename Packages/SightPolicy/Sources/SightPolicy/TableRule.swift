// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

/// A session as the table names it: the agent's place among the actors, the process that started it, and the kind of
/// rule that recognized it.
///
/// 20 bytes where a record holds one: the agent's place, the pid, 8 bytes of start time in microseconds, the rule
/// (1 a code signature, 2 a program's path), 3 zero bytes. In a rule the same fields sit apart (`TableRule`).
struct TableRoot: Hashable {
    let agent: UInt32
    let process: ProcessKey
    let rule: MatchRule

    /// The order of records keyed on a session: `prefix` with the agent's place, then the pid, the start time and
    /// the rule, then two more words.
    func order(prefix: UInt64 = 0, then rest: (UInt64, UInt64) = (0, 0)) -> TableOrder {
        TableOrder(
            first: prefix | UInt64(agent),
            second: TableOrder.word(process.pid),
            third: TableOrder.word(process.startMicroseconds),
            fourth: UInt64(rule.tableCode),
            fifth: rest.0,
            sixth: rest.1
        )
    }

    func write(to writer: inout ByteWriter) {
        writer.u32(agent)
        writer.i32(process.pid)
        writer.i64(process.startMicroseconds)
        writer.u8(rule.tableCode)
        writer.zeros(3)
    }

    static func read(_ reader: ByteReader, at offset: Int, section: TableSection) throws(TableRefusal) -> TableRoot {
        guard let rule = try MatchRule(tableCode: reader.u8(offset + 16)) else { throw .unknownValue(section) }
        guard try reader.isZero(offset + 17, 3) else { throw .paddingNotZero(section) }
        return try TableRoot(
            agent: reader.u32(offset),
            process: ProcessKey(pid: reader.i32(offset + 4), startMicroseconds: reader.i64(offset + 8)),
            rule: rule
        )
    }
}

/// What a rule's destination named before it was expanded, which sets how narrow the rule is (policy-engine §2).
enum TableTarget: UInt8, CaseIterable {
    case host = 1
    case address = 2
    case domain = 3
    case range = 4
    case category = 5
    case service = 6
    case ownModelProvider = 7
    case connectedServices = 8
    case anywhere = 9

    init(_ target: ScopeEntry.Target) {
        switch target {
        case .host: self = .host
        case .address: self = .address
        case .domain: self = .domain
        case .range: self = .range
        case .category: self = .category
        case .service: self = .service
        case .ownModelProvider: self = .ownModelProvider
        case .connectedServices: self = .connectedServices
        case .anywhere: self = .anywhere
        }
    }

    /// As `ScopeEntry.Target.specificity`: 0 for a host or an address, 1 for a domain or a block, 2 for a category, a
    /// service or a group of the agent's, 3 for anywhere.
    var specificity: Int {
        switch self {
        case .host, .address: 0
        case .domain, .range: 1
        case .category, .service, .ownModelProvider, .connectedServices: 2
        case .anywhere: 3
        }
    }
}

/// Whose flows a rule covers, as the table names it.
enum TableSubject: Hashable {
    case session(TableRoot)
    case agentInProject(agent: UInt32, project: UUID)
    case actor(UInt32)
    case everyone

    /// As `RuleSubject.specificity`: 0 for a session, 1 for an agent in a project, 2 for an actor, 3 for everyone.
    var specificity: Int {
        switch self {
        case .session: 0
        case .agentInProject: 1
        case .actor: 2
        case .everyone: 3
        }
    }
}

/// One rule the person wrote, its destination expanded into entries that follow those of every scope and earlier
/// rule.
///
/// 64 bytes: the identifier; the subject (1 a session, 2 an agent in a project, 3 an actor, 4 everyone); the verdict;
/// what the destination named (`TableTarget`); the session's rule; the actor's or agent's place; the session's pid;
/// the count of name entries; the session's start time; the project; the counts of address and group entries. Fields
/// a subject does not use are zero. Sorted as rules are applied: subject, then destination, then the stricter
/// verdict, then the identifier's bytes (`Rule.Precedence`).
struct TableRule: Hashable {
    let id: UUID
    let subject: TableSubject
    let verdict: Verdict
    let target: TableTarget
    let counts: TableCounts

    var order: TableOrder {
        let id = UUIDWords(id)
        return TableOrder(
            first: UInt64(subject.specificity),
            second: UInt64(target.specificity),
            third: UInt64(Verdict.stop.rank - verdict.rank),
            fourth: id.high,
            fifth: id.low
        )
    }

    func write(to writer: inout ByteWriter) {
        writer.uuid(id)
        var root: TableRoot?
        var actor: UInt32 = 0
        var project = UUIDWords.zero
        switch subject {
        case let .session(sessionRoot):
            root = sessionRoot
            actor = sessionRoot.agent
        case let .agentInProject(agent, inProject):
            actor = agent
            project = inProject
        case let .actor(index):
            actor = index
        case .everyone:
            break
        }
        writer.u8(UInt8(subject.specificity + 1))
        writer.u8(verdict.tableCode)
        writer.u8(target.rawValue)
        writer.u8(root?.rule.tableCode ?? 0)
        writer.u32(actor)
        writer.i32(root?.process.pid ?? 0)
        writer.u32(counts.names)
        writer.i64(root?.process.startMicroseconds ?? 0)
        writer.uuid(project)
        writer.u32(counts.addresses)
        writer.u32(counts.groups)
    }

    static func read(_ reader: ByteReader, at offset: Int) throws(TableRefusal) -> TableRule {
        let id = try reader.uuid(offset)
        guard let verdict = try Verdict(tableCode: reader.u8(offset + 17)),
              let target = try TableTarget(rawValue: reader.u8(offset + 18))
        else { throw .unknownValue(.rules) }
        let counts = try TableCounts(
            names: reader.u32(offset + 28),
            addresses: reader.u32(offset + 56),
            groups: reader.u32(offset + 60)
        )
        return try TableRule(
            id: id,
            subject: readSubject(reader, at: offset),
            verdict: verdict,
            target: target,
            counts: counts
        )
    }

    /// The subject, with the session's fields (rule, pid, start) and the project zero where it does not use them.
    private static func readSubject(_ reader: ByteReader, at offset: Int) throws(TableRefusal) -> TableSubject {
        let actor = try reader.u32(offset + 20)
        let ruleByte = try reader.u8(offset + 19)
        let pidUnused = try reader.isZero(offset + 24, 4)
        let startUnused = try reader.isZero(offset + 32, 8)
        let sessionUnused = ruleByte == 0 && pidUnused && startUnused
        let projectUnused = try reader.isZero(offset + 40, 16)
        switch try reader.u8(offset + 16) {
        case 1:
            guard let rule = MatchRule(tableCode: ruleByte) else { throw .unknownValue(.rules) }
            guard projectUnused else { throw .paddingNotZero(.rules) }
            return try .session(TableRoot(
                agent: actor,
                process: ProcessKey(pid: reader.i32(offset + 24), startMicroseconds: reader.i64(offset + 32)),
                rule: rule
            ))
        case 2:
            guard sessionUnused else { throw .paddingNotZero(.rules) }
            return try .agentInProject(agent: actor, project: reader.uuid(offset + 40))
        case 3:
            guard sessionUnused, projectUnused else { throw .paddingNotZero(.rules) }
            return .actor(actor)
        case 4:
            guard sessionUnused, projectUnused, actor == 0 else { throw .paddingNotZero(.rules) }
            return .everyone
        default:
            throw .unknownValue(.rules)
        }
    }
}
