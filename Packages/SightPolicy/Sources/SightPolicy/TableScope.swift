// SPDX-License-Identifier: Apache-2.0

import Foundation

/// How many entries of each section one list of a scope, or one rule, has. A list's entries follow the entries of
/// every list and rule before it, so the counts alone place them.
struct TableCounts: Hashable {
    var names: UInt32 = 0
    var addresses: UInt32 = 0
    var groups: UInt32 = 0

    func write(to writer: inout ByteWriter) {
        writer.u32(names)
        writer.u32(addresses)
        writer.u32(groups)
    }

    static func read(_ reader: ByteReader, at offset: Int) throws(TableRefusal) -> TableCounts {
        try TableCounts(names: reader.u32(offset), addresses: reader.u32(offset + 4), groups: reader.u32(offset + 8))
    }
}

/// One scope: its owner, its project or none, what it does with something new, the preset it came from, and the
/// counts of its three lists' entries, Never first, then Always ask, then May reach.
///
/// 76 bytes: the owner's place among the actors, flags (bit 0: it has a project; bit 1: it is the registry's default
/// for an agent with no scope of its own), the setting for something new, the preset, a zero byte, the identifier,
/// the project (zero when there is none), and three counts for each list. Sorted by owner, then the default scope
/// first, then project.
struct TableScope: Hashable {
    let owner: UInt32
    let project: UUID?
    let fromRegistry: Bool
    let onNew: OnNew
    let preset: PresetKey
    let id: UUID
    /// Never, Always ask, May reach.
    let lists: [TableCounts]

    static let projectFlag: UInt8 = 1
    static let registryFlag: UInt8 = 2

    var order: TableOrder {
        let project = project.map(UUIDWords.init)
        return TableOrder(
            first: UInt64(owner),
            second: project == nil ? 0 : 1,
            third: project?.high ?? 0,
            fourth: project?.low ?? 0
        )
    }

    func write(to writer: inout ByteWriter) {
        writer.u32(owner)
        writer.u8((project == nil ? 0 : Self.projectFlag) | (fromRegistry ? Self.registryFlag : 0))
        writer.u8(onNew.tableCode)
        writer.u8(preset.tableCode)
        writer.u8(0)
        writer.uuid(id)
        writer.uuid(project ?? UUIDWords.zero)
        for list in lists {
            list.write(to: &writer)
        }
    }

    static func read(_ reader: ByteReader, at offset: Int) throws(TableRefusal) -> TableScope {
        let owner = try reader.u32(offset)
        let flags = try reader.u8(offset + 4)
        guard flags & ~(projectFlag | registryFlag) == 0,
              let onNew = try OnNew(tableCode: reader.u8(offset + 5)),
              let preset = try PresetKey(tableCode: reader.u8(offset + 6))
        else { throw .unknownValue(.scopes) }
        let padding = try reader.u8(offset + 7)
        let projectBytesZero = try reader.isZero(offset + 24, 16)
        guard padding == 0, flags & projectFlag != 0 || projectBytesZero else { throw .paddingNotZero(.scopes) }
        let id = try reader.uuid(offset + 8)
        let project = try reader.uuid(offset + 24)
        var lists: [TableCounts] = []
        for list in 0 ..< ScopeList.allCases.count {
            try lists.append(TableCounts.read(reader, at: offset + 40 + list * 12))
        }
        return TableScope(
            owner: owner,
            project: flags & projectFlag != 0 ? project : nil,
            fromRegistry: flags & registryFlag != 0,
            onNew: onNew,
            preset: preset,
            id: id,
            lists: lists
        )
    }
}
