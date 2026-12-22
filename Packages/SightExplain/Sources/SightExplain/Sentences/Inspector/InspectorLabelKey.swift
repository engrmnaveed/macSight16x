// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The headings and the field labels of the connection inspector (`WordsKey` says how they are looked up). All are
/// B10's own.
enum InspectorLabelKey: WordsKey {
    /// "Who" (B10).
    case who
    /// "Where" (B10).
    case place
    /// "How much" (B10).
    case amount
    /// "Actor" (B10).
    case actor
    /// "Session" (B10).
    case session
    /// "Process" (B10).
    case process
    /// "PID" (B10).
    case pid
    /// "Signed by" (B10).
    case signedBy
    /// "Parent chain" (B10).
    case parentChain
    /// "Host" (B10).
    case host
    /// "Name from" (B10; copy guide §5).
    case nameFrom
    /// "Address and port" (B10).
    case addressAndPort
    /// "Owner" (B10).
    case owner
    /// "Category" (B10).
    case category
    /// "First seen" (B10).
    case firstSeen
    /// "Sent" (B10).
    case sent
    /// "Received" (B10).
    case received
    /// "Held for" (B10).
    case heldFor

    // swiftlint:disable:next cyclomatic_complexity
    func resource(_: String, _: String, _: String, _: String) -> LocalizedStringResource {
        let heading: StaticString = "A heading of the connection inspector (16×)."
        let label: StaticString = "A field's label in the connection inspector (16×)."
        return switch self {
        case .who: LocalizedStringResource("Who", comment: heading)
        case .place: LocalizedStringResource("Where", comment: heading)
        case .amount: LocalizedStringResource("How much", comment: heading)
        case .actor: LocalizedStringResource("Actor", comment: label)
        case .session: LocalizedStringResource("Session", comment: label)
        case .process: LocalizedStringResource("Process", comment: label)
        case .pid: LocalizedStringResource("PID", comment: label)
        case .signedBy: LocalizedStringResource("Signed by", comment: label)
        case .parentChain: LocalizedStringResource("Parent chain", comment: label)
        case .host: LocalizedStringResource("Host", comment: label)
        case .nameFrom: LocalizedStringResource("Name from", comment: label)
        case .addressAndPort: LocalizedStringResource("Address and port", comment: label)
        case .owner: LocalizedStringResource("Owner", comment: label)
        case .category: LocalizedStringResource("Category", comment: label)
        case .firstSeen: LocalizedStringResource("First seen", comment: label)
        case .sent: LocalizedStringResource("Sent", comment: label)
        case .received: LocalizedStringResource("Received", comment: label)
        case .heldFor: LocalizedStringResource("Held for", comment: label)
        }
    }
}
