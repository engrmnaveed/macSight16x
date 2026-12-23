// SPDX-License-Identifier: Apache-2.0

import Foundation

/// A session the app knows, pushed to the filter so it can tell the session's project and the sessions it was
/// started inside (actors-and-agents §4).
///
/// 128 bytes: the session (`TableRoot`, 20 bytes); kind (1 an agent's, 2 a bot's); flags (bit 0: the project is
/// known; bit 1: the chain of enclosing sessions is complete); how many enclosing sessions are listed (0 to 4); a zero
/// byte; how many were left out between the outermost and the nearest, which is 0 unless all four slots are used;
/// 4 zero bytes; the project (zero when not known); then four slots of enclosing sessions, outermost first, the unused
/// ones zero, never the session itself and no session twice. Sorted by the session.
struct TableSession: Hashable {
    let root: TableRoot
    let kind: FlowActor.AgentKind

    /// The project, or `nil` if none is known. A session that works in no project reads the same, and the evaluator
    /// holds both to every scope of their agent (policy-engine §8.2).
    let project: UUID?
    let outer: [TableRoot]
    let leftOut: UInt32
    let isComplete: Bool

    static let projectFlag: UInt8 = 1
    static let completeFlag: UInt8 = 2

    /// Whether the sessions it was started inside are not all known: some were left out, or the chain is not
    /// complete. The evaluator then treats the flow as the stricter case.
    var boundsNotFullyKnown: Bool {
        leftOut > 0 || !isComplete
    }

    var order: TableOrder {
        root.order()
    }

    func write(to writer: inout ByteWriter) {
        root.write(to: &writer)
        writer.u8(kind.tableCode)
        writer.u8((project == nil ? 0 : Self.projectFlag) | (isComplete ? Self.completeFlag : 0))
        writer.u8(UInt8(outer.count))
        writer.u8(0)
        writer.u32(leftOut)
        writer.zeros(4)
        writer.uuid(project ?? UUIDWords.zero)
        for slot in 0 ..< TableLimits.sessionsInChain {
            if slot < outer.count {
                outer[slot].write(to: &writer)
            } else {
                writer.zeros(20)
            }
        }
    }

    static func read(_ reader: ByteReader, at offset: Int) throws(TableRefusal) -> TableSession {
        let root = try TableRoot.read(reader, at: offset, section: .sessions)
        guard let kind = try FlowActor.AgentKind(tableCode: reader.u8(offset + 20)) else {
            throw .unknownValue(.sessions)
        }
        let flags = try reader.u8(offset + 21)
        guard flags & ~(projectFlag | completeFlag) == 0 else { throw .unknownValue(.sessions) }
        let count = try Int(reader.u8(offset + 22))
        guard count <= TableLimits.sessionsInChain else { throw .sessionNotValid }
        let padding = try reader.u8(offset + 23)
        let paddingZero = try reader.isZero(offset + 28, 4)
        let slotsZero = try reader.isZero(offset + 48 + count * 20, (TableLimits.sessionsInChain - count) * 20)
        let projectBytesZero = try reader.isZero(offset + 32, 16)
        guard padding == 0, paddingZero, slotsZero, flags & projectFlag != 0 || projectBytesZero else {
            throw .paddingNotZero(.sessions)
        }
        var outer: [TableRoot] = []
        for slot in 0 ..< count {
            try outer.append(TableRoot.read(reader, at: offset + 48 + slot * 20, section: .sessions))
        }
        let leftOut = try reader.u32(offset + 24)
        // Never the session itself or one session twice, and none left out unless the chain is full.
        guard !outer.contains(root), Set(outer).count == outer.count,
              leftOut == 0 || count == TableLimits.sessionsInChain
        else { throw .sessionNotValid }
        let project = try reader.uuid(offset + 32)
        return TableSession(
            root: root,
            kind: kind,
            project: flags & projectFlag != 0 ? project : nil,
            outer: outer,
            leftOut: leftOut,
            isComplete: flags & completeFlag != 0
        )
    }
}
