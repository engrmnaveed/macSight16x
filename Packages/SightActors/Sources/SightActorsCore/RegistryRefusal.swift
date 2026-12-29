// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Why a registry file was refused, the agents' (`AgentRegistry`) or the browsers' (`BrowserCatalog`). Each case is
/// fixed text and carries nothing from the file.
///
/// Any one of these refuses the whole file: no entry is ever dropped, so what is used is exactly what was reviewed.
/// The cases say which rule refused it, for tests and for a contributor checking a file. What a person is told rests
/// only on `kind`.
public enum RegistryRefusal: Error, Sendable, Hashable, CaseIterable, PubliclyLoggable {
    /// What a refusal means to a person, whatever the rule behind it.
    public enum Kind: Sendable, Hashable, CaseIterable, PubliclyLoggable {
        /// The file is larger than any registry may be.
        case tooLarge
        /// The file is for a newer version of Sight.
        case newerSchema
        /// The file breaks a rule of its schema.
        case malformed
    }

    /// The file is larger than `RegistryLimits.fileBytes`.
    case tooLarge
    /// The file is not UTF-8 text.
    case notUTF8
    /// The file is not JSON, or has something after its one value.
    case notJSON
    /// Objects and arrays are nested deeper than `RegistryLimits.depth`.
    case nestedTooDeep
    /// An object names the same key twice. JSON readers differ on which one counts, and a reviewer may have read the
    /// other.
    case duplicateKey
    /// An object has more members than `RegistryLimits.objectMembers`.
    case tooManyMembers
    /// A string is longer than `RegistryLimits.stringBytes`, or a number longer than `RegistryLimits.numberBytes`.
    case textTooLong

    /// The file's schema is newer than this version of Sight reads.
    case newerSchema
    /// The file's schema is not a whole number of at least 1.
    case unsupportedSchema
    /// The file is a different kind of data file.
    case wrongFileKind
    /// An object has a field the schema does not define.
    case unknownField
    /// An object lacks a field the schema requires.
    case missingField
    /// A field holds the wrong type of value, such as `null` or text where a number belongs.
    case wrongType
    /// A field holds a value outside its fixed list.
    case unknownValue
    /// The text `VERIFY` appears: a value still waits to be read from a real installation.
    case placeholder

    /// The sequence is not a whole number of at least 1.
    case badSequence
    /// The date is not a real day written as year, month and day.
    case badDate
    /// The file lists more than `RegistryLimits.entries` entries.
    case tooManyEntries
    /// The file's agent and bot keys and model hosts would cost the decision table's string pool more than
    /// `RegistryLimits.tablePoolBytes`: the file is too costly for the table, whatever its size and counts.
    case tooCostlyForTable

    /// An entry's key is not 1 to 64 lower-case letters, digits and hyphens.
    case badKey
    /// An entry's key starts with `told-`, which is kept for programs the person told Sight about
    /// (`AgentKey.toldPrefix`): no file may name one of those.
    case reservedKey
    /// Two entries have the same key.
    case repeatedKey
    /// Two entries have the same name, compared under canonical equivalence (an accent written as one character or
    /// as a letter and a combining mark, the Kelvin sign or the letter K), so that a person could not tell them
    /// apart where they are shown.
    case repeatedName
    /// A name or vendor is empty, too long, has space at either end or a combining mark at the start, or has a
    /// character that may be drawn as nothing or as something else: a control, format, default-ignorable,
    /// noncharacter, line separator, paragraph separator or private-use character, or one that is newer than
    /// Unicode 15.0 or not assigned at all.
    case badDisplayText
    /// An entry of kind `app` says it starts sessions, which only agents and bots do.
    case appStartsSessions
    /// An entry with the surface `browser` says it starts sessions, whatever its kind. Where a browser connects is not
    /// stored outside a session, and an agent's session is stored, so no entry may be both.
    case browserStartsSessions
    /// An entry has no rules, or more than `RegistryLimits.rules`.
    case badRuleCount
    /// A team identifier is not ten upper-case letters and digits.
    case badTeam
    /// A signing identifier is empty or has characters other than letters, digits, `.`, `-` and `_`.
    case badSigningIdentifier
    /// Two rules claim the same team and signing identifier.
    case repeatedSignature
    /// A path rule's folder is not absolute, has an empty, `.` or `..` component, a character outside printable
    /// ASCII or a component that starts or ends with a space, or its file name is empty, `.`, `..`, has a `/` or has
    /// a space at either end.
    case badPath
    /// A path rule's folder is one macOS owns.
    case systemFolder
    /// A path rule's folder is under one of a fixed list of folders that every account or any mounted disk can write
    /// to, or that belong to a person: temporary and variable folders, mounted disks, network volumes and every home
    /// folder.
    case sharedFolder
    /// A path rule's file name is a listed shell, interpreter or launcher, which runs whatever it is given, or a
    /// listed name followed by a digit and anything after it. The list is of what is known, not complete.
    case interpreter
    /// Two path rules name the same file, ignoring the letter case of ASCII letters.
    case repeatedPath
    /// A model host is not a host name in the written form (`HostName(written:)`): a plain lower-case host name with
    /// at least two labels, whose last label does not start with a digit as the end of an IPv4 address does.
    case badHost
    /// An entry lists more than `RegistryLimits.modelHosts` model hosts.
    case tooManyHosts
    /// An entry lists the same model host twice.
    case repeatedHost

    /// What the refusal means to a person. The switch has no default, so a refusal added later has to be given its
    /// meaning here.
    public var kind: Kind {
        switch self {
        case .tooLarge: .tooLarge
        case .newerSchema: .newerSchema
        case .notUTF8, .notJSON, .nestedTooDeep, .duplicateKey, .tooManyMembers, .textTooLong,
             .unsupportedSchema, .wrongFileKind, .unknownField, .missingField, .wrongType, .unknownValue, .placeholder,
             .badSequence, .badDate, .tooManyEntries, .tooCostlyForTable,
             .badKey, .reservedKey, .repeatedKey, .repeatedName, .badDisplayText,
             .appStartsSessions, .browserStartsSessions,
             .badRuleCount, .badTeam, .badSigningIdentifier, .repeatedSignature,
             .badPath, .systemFolder, .sharedFolder, .interpreter, .repeatedPath,
             .badHost, .tooManyHosts, .repeatedHost:
            .malformed
        }
    }
}

extension RegistryRefusal {
    /// The registry's refusal for a refusal of the strict reader for data files: the case of the same name. The
    /// switch has no default, so a structural refusal added later has to be given a case here.
    init(_ structural: DataFileRefusal) {
        switch structural {
        case .tooLarge: self = .tooLarge
        case .notUTF8: self = .notUTF8
        case .notJSON: self = .notJSON
        case .nestedTooDeep: self = .nestedTooDeep
        case .duplicateKey: self = .duplicateKey
        case .tooManyMembers: self = .tooManyMembers
        case .textTooLong: self = .textTooLong
        }
    }

    /// The registry's refusal for a refusal of the fields every kind of data file shares (`DataFileFields`): the case
    /// of the same name. The switch has no default, so a case added there has to be given a case here.
    init(_ field: DataFileFieldRefusal) {
        switch field {
        case .unknownField: self = .unknownField
        case .missingField: self = .missingField
        case .wrongType: self = .wrongType
        }
    }
}
