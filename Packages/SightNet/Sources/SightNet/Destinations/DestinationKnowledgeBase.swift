// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The services a knowledge base file (`destinations.json`) states, read as hostile input and refused whole if any rule
/// fails, and the lookup from a host or an address to one of them (destinations.md §6).
///
/// Reading goes in this order, and stops at the first refusal: the size, before anything else; the strict reader for
/// data files, with this kind's limits; the schema, before any other field, so that a newer file is told apart; the
/// placeholder `VERIFY` anywhere; the kind, so that another kind of data file is told apart; then every field and
/// every rule of the schema, each domain against the public suffix list given; and last the index, which refuses a
/// domain listed twice or under another of its own service. Nothing here reads a file from disk or checks a digest or
/// a signature: the caller vouches for the bytes first.
///
/// It is not `Codable`: the only way to make one is from a file's bytes, through every rule, or as the knowledge base
/// that lists nothing.
public struct DestinationKnowledgeBase: Sendable {
    /// The schema this version of Sight reads.
    public static let schema = 1

    /// The kind of data file a knowledge base is, as its `kind` field says. A file for another kind is refused.
    public static let fileKind = "destinations"

    /// Raised with every signed release; the only field that orders files.
    public let sequence: Int

    /// The day the file says it was updated, for display only.
    public let updated: DataFileDate

    /// The services, in the order of the file.
    public let services: [DestinationService]

    /// Whether the domains were checked against the public suffix list.
    public let suffixCheck: DestinationSuffixCheck

    /// The public suffix list this knowledge base was read against: the one that checked its domains, and that gives a
    /// host no service names its registrable domain. The policy compiler takes its list from here, so that the table's
    /// classes and its header's "suffix list not known" bit come from one list (policy-engine §8.2).
    public let suffixes: PublicSuffixList

    /// The lookup's index.
    let index: DestinationIndex

    /// Reads a knowledge base file's bytes, checking each domain against `suffixes`, or refuses them with the first
    /// rule they break. A list that was refused or not read checks nothing and refuses nothing: the file is read, and
    /// every match is then shared (`suffixCheck`).
    public init(decoding bytes: some Collection<UInt8>, suffixes: PublicSuffixList) throws(DestinationRefusal) {
        guard bytes.count <= DestinationLimits.fileBytes else { throw .tooLarge }
        let root: DataFileNode
        do throws(DataFileRefusal) {
            root = try DataFileReader.read(Array(bytes), limits: DestinationLimits.structure)
        } catch {
            throw DestinationRefusal(error)
        }
        let file = try DestinationFileReader.read(root, suffixes: suffixes)
        sequence = file.sequence
        updated = file.updated
        services = file.services
        suffixCheck = file.suffixCheck
        self.suffixes = suffixes
        index = try DestinationIndex(services, everyMatchShared: file.suffixCheck != .checked)
    }

    /// A knowledge base that lists nothing, so that every host is not recognized: what is used when no knowledge base
    /// file can be. It comes from no file, so its sequence is 0, which no file may have, and its day is a placeholder,
    /// the earliest a file may give, which is never shown for it.
    public static func listingNothing(suffixes: PublicSuffixList) -> DestinationKnowledgeBase {
        DestinationKnowledgeBase(listingNothingWith: suffixes)
    }

    private init(listingNothingWith suffixes: PublicSuffixList) {
        sequence = 0
        updated = .earliest
        services = []
        suffixCheck = suffixes.refusal.map(DestinationSuffixCheck.notChecked) ?? .checked
        self.suffixes = suffixes
        index = DestinationIndex()
    }
}
