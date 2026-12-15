// SPDX-License-Identifier: Apache-2.0

/// The permission a change was about: the spike's fixed list, and `other` for anything else.
enum PermissionKind: String, ReportEnum {
    case camera, microphone, screenRecording, accessibility, inputMonitoring, fullDiskAccess, documentsFolder
    /// Sending Apple events to other apps.
    case automation
    case contacts, calendars, photos, other

    static let ordered = allCases
}

/// What the observed service text looked like, so that a session can tell whether the documented names below are the
/// ones the event carries, with no text kept.
enum ServiceForm: String, ReportEnum {
    /// Exactly one of the documented names.
    case documentedName
    /// One of the documented names, after 1 to `PermissionClassifier.longestLead` ASCII letters.
    case nameAfterLetters
    /// No text at all.
    case empty
    /// Longer than `ObservedBytes.longest`, and not read.
    case tooLong
    /// None of the above. The kind is `other`.
    case unmatched

    static let ordered = allCases
}

/// A service text's kind and form.
struct ServiceReading: Sendable, Equatable {
    var kind: PermissionKind
    var form: ServiceForm
}

/// Sorts a permission change's service text into a `PermissionKind`.
///
/// The names are the service keys of Apple's public documentation of the privacy preferences policy control payload
/// (Device Management, `PrivacyPreferencesPolicyControl`, `Services`). Whether the event's service text is that name
/// alone, or that name after a fixed lead of letters, is not documented: **Verify**. The classifier accepts both and
/// counts which it saw (`ServiceForm`), so the first session settles it without keeping any text. A service that ends
/// with one of these names after other letters, and is in fact another service, would be counted as this one; the
/// session's notes compare each change made by hand with the kind counted.
enum PermissionClassifier {
    /// The longest run of letters accepted before a documented name.
    static let longestLead = 24

    static let names: [(kind: PermissionKind, name: [UInt8])] = [
        (.camera, Array("Camera".utf8)),
        (.microphone, Array("Microphone".utf8)),
        (.screenRecording, Array("ScreenCapture".utf8)),
        (.accessibility, Array("Accessibility".utf8)),
        (.inputMonitoring, Array("ListenEvent".utf8)),
        (.fullDiskAccess, Array("SystemPolicyAllFiles".utf8)),
        (.documentsFolder, Array("SystemPolicyDocumentsFolder".utf8)),
        (.automation, Array("AppleEvents".utf8)),
        (.contacts, Array("AddressBook".utf8)),
        (.calendars, Array("Calendar".utf8)),
        (.photos, Array("Photos".utf8)),
    ]

    static func classify(service: Span<CChar>) -> ServiceReading {
        if service.isEmpty {
            return ServiceReading(kind: .other, form: .empty)
        }
        if service.count > ObservedBytes.longest {
            return ServiceReading(kind: .other, form: .tooLong)
        }
        for entry in names {
            if ObservedBytes.equals(service, entry.name) {
                return ServiceReading(kind: entry.kind, form: .documentedName)
            }
            let lead = service.count - entry.name.count
            if (1 ... longestLead).contains(lead), ObservedBytes.ends(service, at: lead, with: entry.name),
               ObservedBytes.allLetters(service, upTo: lead)
            {
                return ServiceReading(kind: entry.kind, form: .nameAfterLetters)
            }
        }
        return ServiceReading(kind: .other, form: .unmatched)
    }
}

/// Whose permission changed: the spike's own host app, Terminal, or anything else.
enum SubjectBucket: String, ReportEnum {
    case ours, terminal, other

    static let ordered = allCases
}

/// Sorts a permission change's subject into a `SubjectBucket`. Only a subject named by bundle identifier is compared;
/// a subject of any other identity type is `other`, and the record keeps the identity type beside it.
enum SubjectClassifier {
    /// Terminal's bundle identifier, as the example in `tccutil(1)` gives it (`tccutil reset All com.apple.Terminal`).
    static let terminalBundleID = Array("com.apple.Terminal".utf8)

    static func bucket(identity: Span<CChar>, type: IdentityType, own: OwnIdentity?) -> SubjectBucket {
        guard type == .bundleID, identity.count <= ObservedBytes.longest else {
            return .other
        }
        if let own, ObservedBytes.equals(identity, own.hostBundleID) {
            return .ours
        }
        if ObservedBytes.equals(identity, terminalBundleID) {
            return .terminal
        }
        return .other
    }
}
