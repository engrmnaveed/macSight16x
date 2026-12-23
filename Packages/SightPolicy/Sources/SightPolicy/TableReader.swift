// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The evaluator's only way to the records of its table (policy-engine §8.6).
///
/// What a decision costs is above all how much of the table it reads, and one that reads the same records twice gives
/// the same answer. So a debug build can be given a probe, which is told of every read, whichever part of the evaluator
/// makes it: a new walk is counted without having to say so. The probe is an input, as the table is, and it gives
/// nothing back, so no answer can rest on it. A release build, which the filter is, has no probe and does not ask
/// whether there is one.
struct TableReader: Sendable {
    #if DEBUG
        /// Told of a read: the section of the record or, for the string pool, `.strings` for each string or name that
        /// is looked up or read, however many others the search meets.
        typealias Probe = @Sendable (TableSection) -> Void
    #else
        typealias Probe = Never
    #endif

    let header: TableHeader
    let pool: Strings
    let actors: Records<TableActor>
    let services: Records<TableService>
    let classes: Records<TableClass>
    let scopes: Records<TableScope>
    let nameEntries: Records<TableNameEntry>
    let addressEntries: Records<TableAddressEntry>
    let groupEntries: Records<TableGroupEntry>
    let rules: Records<TableRule>
    let grants: Records<TableGrant>
    let sessions: Records<TableSession>
    let knownNames: Records<TableKnownName>
    let knownAddresses: Records<TableKnownAddress>
    let usualUpload: Records<TableUsualUpload>
    let paused: Records<UInt32>

    init(_ table: DecisionTable, probe: Probe? = nil) {
        header = table.header
        pool = Strings(table.pool, probe)
        actors = Records(table.actors, .actors, probe)
        services = Records(table.services, .services, probe)
        classes = Records(table.classes, .classes, probe)
        scopes = Records(table.scopes, .scopes, probe)
        nameEntries = Records(table.nameEntries, .nameEntries, probe)
        addressEntries = Records(table.addressEntries, .addressEntries, probe)
        groupEntries = Records(table.groupEntries, .groupEntries, probe)
        rules = Records(table.rules, .rules, probe)
        grants = Records(table.grants, .grants, probe)
        sessions = Records(table.sessions, .sessions, probe)
        knownNames = Records(table.knownNames, .knownNames, probe)
        knownAddresses = Records(table.knownAddresses, .knownAddresses, probe)
        usualUpload = Records(table.usualUpload, .usualUpload, probe)
        paused = Records(table.paused, .paused, probe)
    }

    /// The records of one section.
    struct Records<Record: Sendable>: RandomAccessCollection, Sendable {
        private let records: [Record]
        #if DEBUG
            private let section: TableSection
            private let probe: Probe?
        #endif

        fileprivate init(_ records: [Record], _ section: TableSection, _ probe: Probe?) {
            self.records = records
            #if DEBUG
                self.section = section
                self.probe = probe
            #endif
        }

        var startIndex: Int {
            0
        }

        var endIndex: Int {
            records.count
        }

        subscript(place: Int) -> Record {
            #if DEBUG
                probe?(section)
            #endif
            return records[place]
        }
    }

    /// The string pool.
    struct Strings: Sendable {
        private let pool: TablePool
        #if DEBUG
            private let probe: Probe?
        #endif

        fileprivate init(_ pool: TablePool, _ probe: Probe?) {
            self.pool = pool
            #if DEBUG
                self.probe = probe
            #endif
        }

        private var read: TablePool {
            #if DEBUG
                probe?(.strings)
            #endif
            return pool
        }

        /// See `TablePool.places(of:)`.
        func places(of name: HostName) -> NamePlaces {
            read.places(of: name)
        }

        /// See `TablePool.place(of:_:)`.
        func place(of kind: TableString.Kind, _ text: String) -> UInt32? {
            read.place(of: kind, text)
        }

        /// See `TablePool.bytes(_:)`.
        func bytes(_ place: Int) -> ArraySlice<UInt8> {
            read.bytes(place)
        }
    }
}
