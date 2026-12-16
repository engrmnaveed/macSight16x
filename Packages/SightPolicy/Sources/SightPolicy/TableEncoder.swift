// SPDX-License-Identifier: Apache-2.0

/// Writes a decision table as the bytes the filter reads: format version 1, little-endian, an 80-byte header, a
/// directory of every section, then the sections one after another with no gap (policy-engine §8.1). Records are not
/// aligned: every field is read byte by byte.
///
/// The same table always gives the same bytes: every section is in its one order, and nothing depends on a hash
/// seed, a clock or the process.
public enum TableEncoder {
    /// The table's bytes. A table the compiler or the decoder made is never larger than `TableLimits.totalBytes`.
    public static func encode(_ table: DecisionTable) -> [UInt8] {
        let total = table.encodedByteCount
        var writer = ByteWriter(capacity: total)
        writeHeader(table.header, total: total, to: &writer)
        var offset = TableLimits.firstSectionOffset
        for section in TableSection.allCases {
            let count = table.count(section)
            writer.u16(section.rawValue)
            writer.u16(UInt16(section.recordBytes))
            writer.u32(UInt32(offset))
            writer.u32(UInt32(count))
            offset += count * section.recordBytes
        }
        // Each string's kind and length come from the pool's word for it, not from bytes kept from the input, so a word
        // that is wrong gives other bytes and the decoder refuses what it read (`notCanonical`).
        let pool = table.pool
        for place in 0 ..< pool.count {
            writer.u8(pool.kind(place).rawValue)
            writer.u8(UInt8(truncatingIfNeeded: pool.length(place)))
            writer.append(pool.bytes(place))
        }
        table.actors.forEach { $0.write(to: &writer) }
        table.services.forEach { $0.write(to: &writer) }
        table.classes.forEach { $0.write(to: &writer) }
        table.scopes.forEach { $0.write(to: &writer) }
        table.nameEntries.forEach { $0.write(to: &writer) }
        table.addressEntries.forEach { $0.write(to: &writer) }
        table.groupEntries.forEach { $0.write(to: &writer) }
        table.rules.forEach { $0.write(to: &writer) }
        table.grants.forEach { $0.write(to: &writer) }
        table.sessions.forEach { $0.write(to: &writer) }
        table.knownNames.forEach { $0.write(to: &writer) }
        table.knownAddresses.forEach { $0.write(to: &writer) }
        table.usualUpload.forEach { $0.write(to: &writer) }
        table.paused.forEach { writer.u32($0) }
        writer.patch(TableChecksum.crc32(writer.bytes, from: checksumStart), at: checksumOffset)
        return writer.bytes
    }

    /// Where the header's checksum field is.
    static let checksumOffset = 12

    /// Where the bytes the checksum covers start: right after its field.
    static let checksumStart = 16

    private static func writeHeader(_ header: TableHeader, total: Int, to writer: inout ByteWriter) {
        writer.append(TableHeader.mark)
        writer.u16(TableLimits.version)
        writer.u16(UInt16(TableLimits.headerBytes))
        writer.u32(UInt32(total))
        writer.u32(0) // The checksum, written last.
        writer.u64(header.generation)
        writer.u64(header.knowledgeBase.sequence)
        writer.append(header.knowledgeBase.digestPrefix)
        writer.u64(header.registry.sequence)
        writer.append(header.registry.digestPrefix)
        writer.u8(header.mode.tableCode)
        writer.u8(header.settings.agentTimeout.tableCode)
        writer.u8(header.settings.appTimeout.tableCode)
        writer.u8(header.flags)
        writer.i16(header.settings.noteFrom)
        writer.i16(header.settings.holdFrom)
        writer.u16(header.settings.holdTimeoutSeconds)
        writer.u16(header.settings.holdCapSeconds)
        writer.u16(UInt16(TableSection.allCases.count))
        writer.zeros(TableLimits.headerBytes - TableHeader.spareOffset)
    }
}
