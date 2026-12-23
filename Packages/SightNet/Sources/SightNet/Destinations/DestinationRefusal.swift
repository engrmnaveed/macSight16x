// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Why a knowledge base file was refused. Each case is fixed text and carries nothing from the file.
///
/// Any one of these refuses the whole file: no entry is ever dropped, so what is used is exactly what was reviewed.
/// The cases say which rule refused it, for tests and for a contributor checking a file. What a person is told rests
/// only on `kind` (destinations.md §6.2).
public enum DestinationRefusal: Error, Sendable, Hashable, CaseIterable, PubliclyLoggable {
    /// What a refusal means to a person, whatever the rule behind it.
    public enum Kind: Sendable, Hashable, CaseIterable, PubliclyLoggable {
        /// The file is larger than any knowledge base may be.
        case tooLarge
        /// The file is for a newer version of Sight.
        case newerSchema
        /// The file breaks a rule of its schema.
        case malformed
    }

    /// The file is larger than `DestinationLimits.fileBytes`.
    case tooLarge
    /// The file is not UTF-8 text.
    case notUTF8
    /// The file is not JSON, or has something after its one value.
    case notJSON
    /// Objects and arrays are nested deeper than `DestinationLimits.depth`.
    case nestedTooDeep
    /// An object names the same key twice. JSON readers differ on which one counts, and a reviewer may have read the
    /// other.
    case duplicateKey
    /// An object has more members than `DestinationLimits.objectMembers`.
    case tooManyMembers
    /// A string is longer than `DestinationLimits.stringBytes`, or a number longer than
    /// `DestinationLimits.numberBytes`.
    case textTooLong

    /// The file's schema is newer than this version of Sight reads.
    case newerSchema
    /// The file's schema is not a whole number of at least 1.
    case unsupportedSchema
    /// The file is a different kind of data file, such as the agent registry.
    case wrongFileKind
    /// An object has a field the schema does not define.
    case unknownField
    /// An object lacks a field the schema requires.
    case missingField
    /// A field holds the wrong type of value, such as `null` or a number where text belongs.
    case wrongType
    /// A category is not one of the fixed list (`DestinationCategory`), byte for byte.
    case unknownValue
    /// The text `VERIFY` appears: a value still waits to be checked against its source.
    case placeholder
    /// The sequence is not a whole number of at least 1.
    case badSequence
    /// The date is not a real day written as year, month and day.
    case badDate
    /// The file lists more than `DestinationLimits.services` services.
    case tooManyServices
    /// The file lists more than `DestinationLimits.domainsInFile` domains, shared domains included.
    case tooManyDomains
    /// The file's keys, categories and domains would cost the decision table's string pool more than
    /// `DestinationLimits.tablePoolBytes`: the file is too costly for the table, whatever its size and counts.
    case tooCostlyForTable

    /// A service's key is not 1 to 64 lower-case letters, digits and hyphens.
    case badKey
    /// Two services have the same key.
    case repeatedKey
    /// A name, owner or description is empty, too long, has space at either end or a combining mark at the start, or
    /// has a character that may be drawn as nothing or as something else, or one newer than Unicode 15.0
    /// (`DataFileText.isDisplayText`).
    case badDisplayText
    /// Two services have the same name, compared under canonical equivalence, so that a person could not tell them
    /// apart where they are shown.
    case repeatedName
    /// A service lists no domain, more than `DestinationLimits.domains`, or more than `DestinationLimits.sharedDomains`
    /// shared domains.
    case badDomainCount
    /// A service cites no source, or more than `DestinationLimits.sources`.
    case badSourceCount
    /// A source is not an `https://` address of printable ASCII with no space, a host and at most
    /// `DestinationLimits.sourceBytes` bytes.
    case badSource

    /// A domain is not a host name in the written form (`HostName(written:)`): lower-case letters, digits and inner
    /// hyphens, at least two labels, no wildcard, port or final dot, and a last label that does not start with a digit
    /// as the end of an address does.
    case badDomain
    /// A domain has more labels than a list the product decides by can hold (`HostName.maximumListedLabels`), so no
    /// flow would ever be matched by it.
    case domainHasTooManyLabels
    /// A label of a domain has `--` as its third and fourth bytes: an internationalized name in Punycode (`xn--`) or
    /// another form reserved for one.
    case reservedLabel
    /// A domain is, or is under, a name reserved for special use that never reaches a service on the internet:
    /// `localhost`, `local`, `internal`, `invalid`, `onion`, `arpa` or `alt`.
    case specialUseName
    /// The same domain appears twice in the file, in one service or in two, as a domain or as a shared domain.
    case repeatedDomain
    /// A domain is under another domain of the same service, so it adds nothing: an own domain under an own domain, a
    /// shared domain under a shared one, or a shared domain under an own one. Only an own domain under a shared one
    /// may be listed, since it takes that part of the shared name as the service's own.
    case nestedDomain
    /// A service's domain is a public suffix, under either section of the public suffix list, so it would name every
    /// customer under it as that service. Such a name may be listed only as a shared domain.
    case publicSuffix
    /// A service's domain has a public suffix beneath it, under either section of the public suffix list: a rule of
    /// the list is under it, or a wildcard rule is on it or under it. Every customer under that suffix has a name of
    /// their own, so the domain would name them all as that service. Such a name may be listed only as a shared domain.
    case publicSuffixBeneath
    /// A shared domain is a public suffix of the ICANN section, such as a country's own ending. Only endings of the
    /// private section, under which one company's customers get names, and registrable names may be shared.
    case sharedICANNSuffix

    /// What the refusal means to a person.
    public var kind: Kind {
        switch self {
        case .tooLarge: .tooLarge
        case .newerSchema: .newerSchema
        default: .malformed
        }
    }
}

extension DestinationRefusal {
    /// The knowledge base's refusal for a refusal of the strict reader for data files: the case of the same name. The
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

    /// The knowledge base's refusal for a refusal of the fields every kind of data file shares: the case of the same
    /// name.
    init(_ field: DataFileFieldRefusal) {
        switch field {
        case .unknownField: self = .unknownField
        case .missingField: self = .missingField
        case .wrongType: self = .wrongType
        }
    }
}
