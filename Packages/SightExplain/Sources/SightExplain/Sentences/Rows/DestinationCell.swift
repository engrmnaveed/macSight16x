// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// A 4× row's Destination cell (B4): a title, and the host or address beneath it in the frame's smaller type.
///
/// - **A recognized service:** its name, from the knowledge base's entry, over the hosts its connections were named by,
///   the first with how many others ("GitHub" over "api.github.com and 2 more"), or nothing beneath when the address
///   alone led to the service.
/// - **An unrecognized host:** "Not recognized" over the host, cut from the left when long, never inside its
///   registrable domain. A limit, not what is right: a host that matched a shared domain reads "Not recognized" too,
///   since `Destination` carries the same naming for it as for an unknown host and does not say that it matched (the
///   lead's ruling 3 on this piece; a ticket for the piece that next changes `Destination`).
/// - **An address:** "Not recognized" over the address, or "Not named yet" where names are not covered at all.
/// - **This Mac:** "This Mac" over the name the knowledge base gives what listens there, if any. Its port is the
///   detail strip's Port field's (`DetailFields.port`), not this cell's.
/// - **Not kept** (`Destination.Naming.notKept`): "Not kept", with nothing beneath (`../decisions.md` #98).
/// - **Another account's connection** (`Subject.Account.another`): "Another account on this Mac" over its address
///   alone, never a site name (`../decisions.md` #62 a), or over nothing when its destination is not kept.
///
/// A name the program supplied (`Destination.claim`) is never shown here: it is not where the connection went (the
/// lead's ruling L7 on M2-10). Every name is placed with its span, as in a sentence; an address is not a name and has
/// none.
public struct DestinationCell: Sendable, Hashable {
    /// The cell's first line.
    public let title: Sentence

    /// The host or address beneath it, or `nil` when there is none to show.
    public let detail: Sentence?

    /// The cell of a burst's row.
    public init(_ burst: Burst, context: SentenceContext) {
        let destination = burst.destination
        guard burst.subject.account == .person else {
            title = Sentence(body: RowKey.anotherAccount.text())
            if case let .address(address, _) = destination.naming {
                detail = Sentence(body: address.sentenceText)
            } else {
                detail = nil
            }
            return
        }
        switch destination.naming {
        case let .service(_, name, _):
            title = Sentence(
                body: SentenceName(service: name).placed(.destination, bracketed: false)
                    ?? RowKey.noReadableService.text()
            )
            detail = Self.hosts(burst.hosts, context)
        case let .host(bound):
            title = Sentence(body: RowKey.notRecognized.text())
            detail = Self.host(bound.host, context).map { Sentence(body: $0) }
        case let .address(address, .notReported):
            title = Sentence(body: RowKey.notRecognized.text())
            detail = Sentence(body: address.sentenceText)
        case let .address(address, .notCovered):
            title = Sentence(body: RowKey.notNamedYet.text())
            detail = Sentence(body: address.sentenceText)
        case let .thisMac(name, _):
            title = Sentence(body: RowKey.thisMac.text())
            detail = name.flatMap { SentenceName(service: $0).placed(.destination, bracketed: false) }
                .map { Sentence(body: $0) }
        case .notKept:
            title = Sentence(body: RowKey.notKept.text())
            detail = nil
        }
    }

    /// A host as a cell places it, with its span.
    private static func host(_ host: HostName, _ context: SentenceContext) -> String? {
        SentenceName(host: host, suffixes: context.suffixes).placed(.destination, bracketed: false)
    }

    /// The hosts a service's connections were named by: the first, then how many others.
    private static func hosts(_ hosts: Burst.Hosts, _ context: SentenceContext) -> Sentence? {
        guard let first = hosts.named.first, let placed = host(first, context) else { return nil }
        return Sentence(body: RowList.text(
            placed,
            others: hosts.named.count - 1,
            someOnlyCounted: hosts.leftOut > 0,
            formatter: context.formatter
        ))
    }
}
