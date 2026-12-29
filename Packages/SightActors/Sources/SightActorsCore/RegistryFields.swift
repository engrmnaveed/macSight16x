// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The members of one JSON object, read by exact key: the fields every kind of data file shares (`DataFileFields` in
/// SightCore), with each of its refusals put as the registry's case of the same name.
struct RegistryFields {
    let fields: DataFileFields

    /// The object's members, or a refusal if the value is not an object.
    init(_ node: JSONNode) throws(RegistryRefusal) {
        fields = try Self.mapped { () throws(DataFileFieldRefusal) in try DataFileFields(node) }
    }

    /// Refuses a member whose key is not one of these.
    func allow(_ keys: [String]) throws(RegistryRefusal) {
        try Self.mapped { () throws(DataFileFieldRefusal) in try fields.allow(keys) }
    }

    /// The value under a key, compared byte for byte, or a refusal if there is none.
    func value(_ key: String) throws(RegistryRefusal) -> JSONNode {
        try Self.mapped { () throws(DataFileFieldRefusal) in try fields.value(key) }
    }

    func string(_ key: String) throws(RegistryRefusal) -> String {
        try Self.mapped { () throws(DataFileFieldRefusal) in try fields.string(key) }
    }

    func bool(_ key: String) throws(RegistryRefusal) -> Bool {
        try Self.mapped { () throws(DataFileFieldRefusal) in try fields.bool(key) }
    }

    func array(_ key: String) throws(RegistryRefusal) -> [JSONNode] {
        try Self.mapped { () throws(DataFileFieldRefusal) in try fields.array(key) }
    }

    /// What `read` gives, or its refusal as the registry's case of the same name.
    private static func mapped<Value>(_ read: () throws(DataFileFieldRefusal) -> Value) throws(RegistryRefusal)
        -> Value
    {
        do throws(DataFileFieldRefusal) {
            return try read()
        } catch {
            throw RegistryRefusal(error)
        }
    }
}

/// What the registry's two kinds of file, the agents and the browsers, begin with, and the one list each holds.
struct RegistryFileHead {
    /// Raised with every release of the file.
    let sequence: Int

    /// The day the file says it was updated.
    let updated: RegistryDate

    /// The nodes of its list, not read yet.
    let list: [JSONNode]

    /// Reads the top of a file of this kind, whose list stands under `listField`, or gives the first rule it breaks:
    /// the schema before any other field, so that a newer file is told apart; the placeholder anywhere; then the
    /// fields.
    init(_ root: JSONNode, kind: String, schema newest: Int, listField: String) throws(RegistryRefusal) {
        let file = try RegistryFields(root)
        guard case let .number(schemaText) = try file.value("schema") else { throw .wrongType }
        guard let schema = DataFileText.wholeNumber(schemaText), schema >= 1 else { throw .unsupportedSchema }
        guard schema <= newest else { throw .newerSchema }
        guard !DataFileText.hasPlaceholder(in: root) else { throw .placeholder }
        try file.allow(["schema", "kind", "sequence", "updated", listField])

        guard try file.string("kind").utf8.elementsEqual(kind.utf8) else { throw .wrongFileKind }
        guard case let .number(sequenceText) = try file.value("sequence") else { throw .wrongType }
        guard let sequence = DataFileText.wholeNumber(sequenceText), sequence >= 1 else { throw .badSequence }
        guard let updated = try RegistryDate(text: file.string("updated")) else { throw .badDate }
        self.sequence = sequence
        self.updated = updated
        list = try file.array(listField)
    }
}
