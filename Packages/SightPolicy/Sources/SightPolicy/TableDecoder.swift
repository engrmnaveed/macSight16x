// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Reads a decision table from bytes that may be hostile: the filter's side of `TableEncoder` (policy-engine §8.1).
///
/// Every check comes before the data it guards is read. The size first, before anything is copied; then the header:
/// the mark, the version (exactly 1), the lengths, the checksum, and every value; then the directory: each section
/// once and in order, with this version's record size, a count under its cap, and a place right after the section
/// before it, computed with overflow checked, inside the bytes. Then what the counts alone show: no more strings,
/// actors or services than records that could refer to them. Only then is anything allocated, and never more than a
/// section's cap; the entry counts are checked against the scopes and rules before the entries are read. Each record's
/// kinds must be known and its padding zero; every reference must be in range and of the right kind; names are read
/// again by the host-name rule; blocks, ports, grants and sessions are checked by the model's own rules; every section
/// is in strictly ascending order; each rule's entries are what its destination names; and what an entry may match on
/// is what its verdict, its kind and the header say. Last, encoding the result must give the input bytes. Records are
/// not aligned: every field is read byte by byte.
///
/// It reads through `ByteReader`, which checks every read: no pointer, no recursion, nothing that traps. A refusal
/// carries nothing from the bytes.
public enum TableDecoder {
    /// The table the bytes hold, or the first rule they break.
    public static func decode(_ bytes: [UInt8]) throws(TableRefusal) -> DecisionTable {
        guard bytes.count <= TableLimits.totalBytes else { throw .tooLarge }
        let reader = ByteReader(bytes)
        let header = try readHeader(reader)
        let places = try readDirectory(reader)
        var decoding = TableDecoding(reader: reader, places: places, header: header)
        let table = try decoding.table()
        try requireCanonical(table, bytes: bytes)
        return table
    }

    /// Refuses bytes that are not exactly what encoding the table gives.
    static func requireCanonical(_ table: DecisionTable, bytes: [UInt8]) throws(TableRefusal) {
        guard TableEncoder.encode(table) == bytes else { throw .notCanonical }
    }

    /// The header: what frames the table first (mark, version, lengths, checksum), then its values.
    private static func readHeader(_ reader: ByteReader) throws(TableRefusal) -> TableHeader {
        guard reader.count >= TableLimits.headerBytes else { throw .truncated }
        guard try reader.array(0, 4) == TableHeader.mark else { throw .notATable }
        let version = try reader.u16(4)
        guard version <= TableLimits.version else { throw .newerVersion }
        guard version == TableLimits.version else { throw .versionNotSupported }
        guard try Int(reader.u16(6)) == TableLimits.headerBytes else { throw .headerLengthWrong }
        guard try Int(reader.u32(8)) == reader.count else { throw .totalLengthWrong }
        guard try reader.u32(TableEncoder.checksumOffset)
            == TableChecksum.crc32(reader.bytes, from: TableEncoder.checksumStart)
        else { throw .checksumMismatch }
        guard try Int(reader.u16(68)) == TableSection.allCases.count else { throw .sectionCountWrong }
        let spare = TableHeader.spareOffset
        guard try reader.isZero(spare, TableLimits.headerBytes - spare) else { throw .headerPaddingNotZero }
        return try readHeaderValues(reader)
    }

    /// The header's values: the generation, the identities, the mode, the flags, and the settings as
    /// `PolicySettings` checks them.
    private static func readHeaderValues(_ reader: ByteReader) throws(TableRefusal) -> TableHeader {
        let flags = try reader.u8(59)
        guard flags & ~TableHeader.knownFlags == 0,
              let mode = try Mode(tableCode: reader.u8(56)),
              let agentTimeout = try PolicySettings.TimeoutVerdict(tableCode: reader.u8(57)),
              let appTimeout = try PolicySettings.TimeoutVerdict(tableCode: reader.u8(58))
        else { throw .headerValueUnknown }
        let settings: PolicySettings
        do {
            settings = try PolicySettings(
                noteFrom: reader.i16(60),
                holdFrom: reader.i16(62),
                holdTimeoutSeconds: reader.u16(64),
                holdCapSeconds: reader.u16(66),
                agentTimeout: agentTimeout,
                appTimeout: appTimeout
            )
        } catch {
            throw .settingsNotValid
        }
        // Eight bytes are always enough for an identity.
        guard let knowledgeBase = try DataIdentity(sequence: reader.u64(24), digest: reader.array(32, 8)),
              let registry = try DataIdentity(sequence: reader.u64(40), digest: reader.array(48, 8))
        else { throw .truncated }
        return try TableHeader(
            generation: reader.u64(16),
            knowledgeBase: knowledgeBase,
            registry: registry,
            mode: mode,
            settings: settings,
            allAgentsPaused: flags & TableHeader.allAgentsPausedFlag != 0,
            suffixListNotKnown: flags & TableHeader.suffixListNotKnownFlag != 0,
            knownShed: flags & TableHeader.knownShedFlag != 0,
            usualUploadsShed: flags & TableHeader.usualUploadsShedFlag != 0,
            sessionsShed: flags & TableHeader.sessionsShedFlag != 0
        )
    }

    /// Where each section is: checked in full before anything is read from or allocated for any section.
    private static func readDirectory(_ reader: ByteReader) throws(TableRefusal) -> [TableDecoding.Place] {
        guard reader.count >= TableLimits.firstSectionOffset else { throw .truncated }
        var places: [TableDecoding.Place] = []
        places.reserveCapacity(TableSection.allCases.count)
        var expected = TableLimits.firstSectionOffset
        for (index, section) in TableSection.allCases.enumerated() {
            let entry = TableLimits.headerBytes + index * TableLimits.directoryEntryBytes
            guard try reader.u16(entry) == section.rawValue else { throw .sectionOutOfOrder(section) }
            guard try Int(reader.u16(entry + 2)) == section.recordBytes else { throw .recordSizeWrong(section) }
            let offset = try Int(reader.u32(entry + 4))
            let count = try Int(reader.u32(entry + 8))
            guard count <= section.maximumCount else { throw .tooManyRecords(section) }
            guard offset == expected else { throw .sectionNotContiguous(section) }
            let (size, sizeOverflow) = count.multipliedReportingOverflow(by: section.recordBytes)
            let (end, endOverflow) = offset.addingReportingOverflow(size)
            guard !sizeOverflow, !endOverflow, end <= reader.count else { throw .sectionPastEnd(section) }
            places.append(TableDecoding.Place(offset: offset, count: count))
            expected = end
        }
        guard expected == reader.count else { throw .bytesAfterSections }
        return places
    }
}
