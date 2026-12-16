// SPDX-License-Identifier: Apache-2.0

import Foundation

/// A permission in a sentence's words (`WordsKey` says how they are looked up): what it lets an app do, what it is
/// called, and what a use of it is. Each is a fixed phrase for each kind (`PermissionKind`), never a name read from the
/// system.
///
/// The abilities are the copy guide's (§8, the table of permissions, "What it can do", B12), in lower case inside a
/// sentence; "Accessibility" is §3's. The rest are proposals, listed in `docs/engineering/views.md` §12.7.
enum PermissionPhrase: WordsKey {
    // What it lets an app do, after "can" (§8).

    /// "use your microphone".
    case useMicrophone
    /// "use your camera".
    case useCamera
    /// "record your screen".
    case recordScreen
    /// "read all your files" (§3, Inherited access).
    case readAllFiles
    /// "control your Mac".
    case controlMac
    /// "read your Documents folder".
    case readDocuments

    // What it is called, after "was given" and "has". The two that macOS names as a thing of their own are named so;
    // the others are access to something.

    /// "access to your microphone". Proposal.
    case microphoneAccess
    /// "access to your camera". Proposal.
    case cameraAccess
    /// "access to record your screen". Proposal.
    case screenAccess
    /// "Full Disk Access". Proposal, after macOS's own name.
    case fullDiskAccess
    /// "Accessibility" (§3, Permission granted and Not visible).
    case accessibility
    /// "access to your Documents folder". Proposal.
    case documentsAccess

    // What a use of it is, after "used". Full Disk Access and Accessibility use their names.

    /// "your microphone" (§3, Permission use).
    case microphone
    /// "your camera". Proposal.
    case camera
    /// "screen recording". Proposal.
    case screenRecording
    /// "your Documents folder". Proposal.
    case documentsFolder

    /// What the permission lets an app do: "use your microphone".
    static func ability(_ kind: PermissionKind) -> PermissionPhrase {
        switch kind {
        case .microphone: .useMicrophone
        case .camera: .useCamera
        case .screenRecording: .recordScreen
        case .fullDiskAccess: .readAllFiles
        case .accessibility: .controlMac
        case .documentsFolder: .readDocuments
        }
    }

    /// What the permission is called: "Accessibility", "access to your camera".
    static func name(_ kind: PermissionKind) -> PermissionPhrase {
        switch kind {
        case .microphone: .microphoneAccess
        case .camera: .cameraAccess
        case .screenRecording: .screenAccess
        case .fullDiskAccess: .fullDiskAccess
        case .accessibility: .accessibility
        case .documentsFolder: .documentsAccess
        }
    }

    /// What a use of the permission is: "your microphone".
    static func use(_ kind: PermissionKind) -> PermissionPhrase {
        switch kind {
        case .microphone: .microphone
        case .camera: .camera
        case .screenRecording: .screenRecording
        case .fullDiskAccess: .fullDiskAccess
        case .accessibility: .accessibility
        case .documentsFolder: .documentsFolder
        }
    }

    // swiftlint:disable:next cyclomatic_complexity
    func resource(_: String, _: String, _: String, _: String) -> LocalizedStringResource {
        let can: StaticString = "What a permission lets an app do, after 'can' in a sentence."
        let called: StaticString = "A permission's name, after 'was given' or 'has' in a sentence."
        let used: StaticString = "What an app used, after 'used' in a sentence."
        return switch self {
        case .useMicrophone: LocalizedStringResource("use your microphone", comment: can)
        case .useCamera: LocalizedStringResource("use your camera", comment: can)
        case .recordScreen: LocalizedStringResource("record your screen", comment: can)
        case .readAllFiles: LocalizedStringResource("read all your files", comment: can)
        case .controlMac: LocalizedStringResource("control your Mac", comment: can)
        case .readDocuments: LocalizedStringResource("read your Documents folder", comment: can)
        case .microphoneAccess: LocalizedStringResource("access to your microphone", comment: called)
        case .cameraAccess: LocalizedStringResource("access to your camera", comment: called)
        case .screenAccess: LocalizedStringResource("access to record your screen", comment: called)
        case .fullDiskAccess: LocalizedStringResource("Full Disk Access", comment: called)
        case .accessibility: LocalizedStringResource("Accessibility", comment: called)
        case .documentsAccess: LocalizedStringResource("access to your Documents folder", comment: called)
        case .microphone: LocalizedStringResource("your microphone", comment: used)
        case .camera: LocalizedStringResource("your camera", comment: used)
        case .screenRecording: LocalizedStringResource("screen recording", comment: used)
        case .documentsFolder: LocalizedStringResource("your Documents folder", comment: used)
        }
    }
}
