// SPDX-License-Identifier: Apache-2.0

// The system's own small enumerations, mirrored as fixed cases. The client hands in the system's raw number; each is
// mapped by its place in the SDK's declaration (`EndpointSecurity/ESTypes.h`, macOS 27.3 SDK), and any number past the
// end is `other`. Mapping by place keeps every function here a table look-up. FixedCaseTests pins each table, number
// by number; the client's own tests compare the numbers with the SDK's constants once it imports the framework.

/// How a permission's record changed (`es_tcc_event_type_t`).
enum PermissionChangeType: String, ReportEnum {
    case unknown, create, modify, delete, other

    static let ordered = allCases
    private static let byNumber: [PermissionChangeType] = [.unknown, .create, .modify, .delete]

    static func from(raw: UInt32) -> PermissionChangeType {
        Int(raw) < byNumber.count ? byNumber[Int(raw)] : .other
    }
}

/// The right a permission change left (`es_tcc_authorization_right_t`).
enum AuthorizationRight: String, ReportEnum {
    case denied, unknown, allowed, limited, addModifyAdded
    /// The header's session right (`SESSION_PID`): allowed for one process's session.
    case sessionProcess
    case learnMore, other

    static let ordered = allCases
    private static let byNumber: [AuthorizationRight] = [
        .denied, .unknown, .allowed, .limited, .addModifyAdded, .sessionProcess, .learnMore,
    ]

    static func from(raw: UInt32) -> AuthorizationRight {
        Int(raw) < byNumber.count ? byNumber[Int(raw)] : .other
    }
}

/// Why a permission changed (`es_tcc_authorization_reason_t`).
enum AuthorizationReason: String, ReportEnum {
    /// The header's reason `NONE`.
    case noReason
    case error
    /// The person answered a prompt.
    case userConsent
    /// The person changed it in System Settings.
    case userSet
    /// A system process changed it.
    case systemSet
    case servicePolicy, mdmPolicy, serviceOverridePolicy, missingUsageString, promptTimeout, preflightUnknown
    case entitled, appTypePolicy, promptCancel, other

    static let ordered = allCases
    private static let byNumber: [AuthorizationReason] = [
        .noReason, .error, .userConsent, .userSet, .systemSet, .servicePolicy, .mdmPolicy, .serviceOverridePolicy,
        .missingUsageString, .promptTimeout, .preflightUnknown, .entitled, .appTypePolicy, .promptCancel,
    ]

    static func from(raw: UInt32) -> AuthorizationReason {
        Int(raw) < byNumber.count ? byNumber[Int(raw)] : .other
    }
}

/// What kind of subject a permission change names (`es_tcc_identity_type_t`).
enum IdentityType: String, ReportEnum {
    case bundleID, executable, policy, fileProviderDomain, other

    static let ordered = allCases
    private static let byNumber: [IdentityType] = [.bundleID, .executable, .policy, .fileProviderDomain]

    static func from(raw: UInt32) -> IdentityType {
        Int(raw) < byNumber.count ? byNumber[Int(raw)] : .other
    }
}

/// What kind of startup item an event is about (`es_btm_item_type_t`).
enum StartupItemType: String, ReportEnum {
    case userItem, app, loginItem, agent, daemon, other

    static let ordered = allCases
    private static let byNumber: [StartupItemType] = [.userItem, .app, .loginItem, .agent, .daemon]

    static func from(raw: UInt32) -> StartupItemType {
        Int(raw) < byNumber.count ? byNumber[Int(raw)] : .other
    }
}

/// What a request for a new client came to (`es_new_client_result_t`). `notPermitted` is the answer when the client
/// has no Full Disk Access, which the header says can be recovered from: the client tries again later.
enum NewClientOutcome: String, ReportEnum {
    case success, invalidArgument, internalError, notEntitled, notPermitted, notPrivileged, tooManyClients, other

    static let ordered = allCases
    private static let byNumber: [NewClientOutcome] = [
        .success, .invalidArgument, .internalError, .notEntitled, .notPermitted, .notPrivileged, .tooManyClients,
    ]

    static func from(raw: UInt32) -> NewClientOutcome {
        Int(raw) < byNumber.count ? byNumber[Int(raw)] : .other
    }
}

/// Whose a startup item is, from its user number, which is never kept: the system's, nobody's, or an account's.
enum OwnerBucket: String, ReportEnum {
    case root, nobody, account

    static let ordered = allCases
    /// `nobody`, -2 as an unsigned user number (`ESMessage.h`, the `uid` field of a startup item).
    static let nobodyNumber = UInt32.max - 1

    static func from(uid: UInt32) -> OwnerBucket {
        switch uid {
        case 0: .root
        case nobodyNumber: .nobody
        default: .account
        }
    }
}

/// How a file was opened, from the kernel's open flags (`FREAD` 0x1 and `FWRITE` 0x2, in the SDK's file-control
/// header; `ESMessage.h` says the event carries these, not the `O_` flags).
enum FileAccess: String, ReportEnum {
    case read, write, readWrite, neither

    static let ordered = allCases
    static let readFlag: Int32 = 0x1
    static let writeFlag: Int32 = 0x2

    static func from(flags: Int32) -> FileAccess {
        switch (flags & readFlag != 0, flags & writeFlag != 0) {
        case (true, false): .read
        case (false, true): .write
        case (true, true): .readWrite
        case (false, false): .neither
        }
    }
}

/// A step of a client's setup, or its end, that the system can refuse after the client exists. Each refusal is
/// counted.
enum SetupStep: String, ReportEnum {
    /// Asking for the client's kinds.
    case subscribe
    /// Clearing the target-path mutes before inverting them (file client only).
    case clearTargetMutes
    /// Inverting target-path muting (file client only).
    case invertTargetMutes
    /// Adding one watch-list entry as a mute target (file client only).
    case addTargetMute
    /// Ending the client, when it is refused or when the client stops.
    case endClient

    static let ordered = allCases
}
