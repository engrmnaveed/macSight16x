// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet

/// One time-boxed grant: whose flows, which one destination, what kind, and from when until when.
///
/// 80 bytes: the identifier; the subject (1 a session, 2 an actor); the kind (1 for a session, 2 until a time); the
/// session's rule; the destination (1 a host name, 2 an address); the address's family; 3 zero bytes; the actor's or
/// session agent's place; the session's pid; its start time; the issue and expiry in microseconds; the host name's
/// string reference; 4 zero bytes; the address in 16 bytes. Fields the grant does not use are zero. Sorted by subject
/// (kind, place, pid, start, rule), then identifier.
struct TableGrant: Hashable {
    enum Subject: Hashable {
        case session(TableRoot)
        case actor(UInt32)
    }

    enum Destination: Hashable {
        /// One host name, matched exactly and only when bound to the address.
        case host(UInt32)
        /// One address, in its one form.
        case address(PolicyAddress)
    }

    let id: UUID
    let subject: Subject
    let kind: Grant.Kind
    let destination: Destination
    let issued: PolicyTime
    let expires: PolicyTime

    var order: TableOrder {
        let id = UUIDWords(id)
        switch subject {
        case let .session(root):
            return root.order(prefix: 1 << 32, then: (id.high, id.low))
        case let .actor(actor):
            return TableOrder(first: 2 << 32 | UInt64(actor), fifth: id.high, sixth: id.low)
        }
    }

    func write(to writer: inout ByteWriter) {
        writer.uuid(id)
        var root: TableRoot?
        var actor: UInt32 = 0
        switch subject {
        case let .session(sessionRoot):
            root = sessionRoot
            actor = sessionRoot.agent
        case let .actor(index):
            actor = index
        }
        writer.u8(root == nil ? 2 : 1)
        writer.u8(kind.tableCode)
        writer.u8(root?.rule.tableCode ?? 0)
        var name: UInt32 = 0
        var address: PolicyAddress?
        switch destination {
        case let .host(host):
            writer.u8(1)
            writer.u8(0)
            name = host
        case let .address(value):
            writer.u8(2)
            writer.u8(value.family.tableCode)
            address = value
        }
        writer.zeros(3)
        writer.u32(actor)
        writer.i32(root?.process.pid ?? 0)
        writer.i64(root?.process.startMicroseconds ?? 0)
        writer.i64(issued.microseconds)
        writer.i64(expires.microseconds)
        writer.u32(name)
        writer.zeros(4)
        if let address {
            writer.address(address)
        } else {
            writer.zeros(16)
        }
    }

    static func read(_ reader: ByteReader, at offset: Int) throws(TableRefusal) -> TableGrant {
        let id = try reader.uuid(offset)
        guard let kind = try Grant.Kind(tableCode: reader.u8(offset + 17)) else { throw .unknownValue(.grants) }
        guard try reader.isZero(offset + 21, 3), try reader.isZero(offset + 60, 4) else {
            throw .paddingNotZero(.grants)
        }
        let grant = try TableGrant(
            id: id,
            subject: readSubject(reader, at: offset),
            kind: kind,
            destination: readDestination(reader, at: offset),
            issued: PolicyTime(microseconds: reader.i64(offset + 40)),
            expires: PolicyTime(microseconds: reader.i64(offset + 48))
        )
        guard grant.holdsGrantRules else { throw .grantNotValid }
        return grant
    }

    /// The subject, with the session's fields zero for an actor.
    private static func readSubject(_ reader: ByteReader, at offset: Int) throws(TableRefusal) -> Subject {
        let actor = try reader.u32(offset + 24)
        let rule = try reader.u8(offset + 18)
        switch try reader.u8(offset + 16) {
        case 1:
            guard let rule = MatchRule(tableCode: rule) else { throw .unknownValue(.grants) }
            return try .session(TableRoot(
                agent: actor,
                process: ProcessKey(pid: reader.i32(offset + 28), startMicroseconds: reader.i64(offset + 32)),
                rule: rule
            ))
        case 2:
            guard rule == 0, try reader.isZero(offset + 28, 12) else { throw .paddingNotZero(.grants) }
            return .actor(actor)
        default:
            throw .unknownValue(.grants)
        }
    }

    /// The destination: a host name with no address, or an address in its one form with no name.
    private static func readDestination(_ reader: ByteReader, at offset: Int) throws(TableRefusal) -> Destination {
        let family = try reader.u8(offset + 20)
        switch try reader.u8(offset + 19) {
        case 1:
            guard family == 0, try reader.isZero(offset + 64, 16) else { throw .paddingNotZero(.grants) }
            return try .host(reader.u32(offset + 56))
        case 2:
            guard let family = InternetAddress.Family(tableCode: family) else { throw .unknownValue(.grants) }
            guard try reader.isZero(offset + 56, 4) else { throw .paddingNotZero(.grants) }
            guard let address = try reader.address(offset + 64, family: family), address.isCanonical else {
                throw .addressNotValid(.grants)
            }
            return .address(address)
        default:
            throw .unknownValue(.grants)
        }
    }

    /// Whether a `Grant` with these times, kind and kind of subject could be made: it ends after it starts, lasts
    /// at most `Grant.longest`, and names a session if it is for one. The model's own initializer decides, with
    /// stand-ins for what it does not check.
    var holdsGrantRules: Bool {
        let stand: GrantSubject? = switch subject {
        case let .session(root):
            try? GrantSubject.session(root: SessionRoot(
                process: root.process,
                agent: AgentKey(rawValue: "a"),
                rule: root.rule
            ))
        case .actor:
            GrantSubject.actor(.system)
        }
        guard let stand else { return false }
        return (try? Grant(
            id: GrantID(rawValue: id),
            subject: stand,
            destination: .address(.ipv4(0, 0, 0, 0)),
            kind: kind,
            issued: issued,
            expires: expires
        )) != nil
    }
}
