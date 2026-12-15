// SPDX-License-Identifier: Apache-2.0

@testable import S6Shared
import Testing

/// The system's small enumerations, number by number, as `EndpointSecurity/ESTypes.h` (macOS 27.3 SDK) declares them.
/// A number past the end of each is `other`, never a trap.
struct FixedCaseTests {
    @Test func `permission change types follow the header`() {
        #expect((0 ... 4).map { PermissionChangeType.from(raw: $0) } == [.unknown, .create, .modify, .delete, .other])
        #expect(PermissionChangeType.from(raw: .max) == .other)
    }

    @Test func `authorization rights follow the header`() {
        #expect((0 ... 7).map { AuthorizationRight.from(raw: $0) } == [
            .denied, .unknown, .allowed, .limited, .addModifyAdded, .sessionProcess, .learnMore, .other,
        ])
        #expect(AuthorizationRight.from(raw: .max) == .other)
    }

    @Test func `authorization reasons follow the header`() {
        #expect((0 ... 14).map { AuthorizationReason.from(raw: $0) } == [
            .noReason, .error, .userConsent, .userSet, .systemSet, .servicePolicy, .mdmPolicy, .serviceOverridePolicy,
            .missingUsageString, .promptTimeout, .preflightUnknown, .entitled, .appTypePolicy, .promptCancel, .other,
        ])
        #expect(AuthorizationReason.from(raw: .max) == .other)
    }

    @Test func `identity types, startup item types and new-client outcomes follow the header`() {
        #expect((0 ... 4).map { IdentityType.from(raw: $0) } == [
            .bundleID, .executable, .policy, .fileProviderDomain, .other,
        ])
        #expect((0 ... 5).map { StartupItemType.from(raw: $0) } == [
            .userItem,
            .app,
            .loginItem,
            .agent,
            .daemon,
            .other,
        ])
        #expect((0 ... 7).map { NewClientOutcome.from(raw: $0) } == [
            .success, .invalidArgument, .internalError, .notEntitled, .notPermitted, .notPrivileged, .tooManyClients,
            .other,
        ])
        #expect(IdentityType.from(raw: .max) == .other)
        #expect(StartupItemType.from(raw: .max) == .other)
        #expect(NewClientOutcome.from(raw: .max) == .other)
    }

    @Test func `a startup item's owner is only a bucket of its user number`() {
        #expect(OwnerBucket.from(uid: 0) == .root)
        #expect(OwnerBucket.from(uid: UInt32(bitPattern: -2)) == .nobody)
        #expect(OwnerBucket.from(uid: 501) == .account)
        #expect(OwnerBucket.from(uid: .max) == .account)
    }

    @Test(arguments: [
        (Int32(0), FileAccess.neither), (0x1, .read), (0x2, .write), (0x3, .readWrite), (0x200, .neither),
        (0x201, .read), (-1, .readWrite), (Int32.min, .neither),
    ] as [(Int32, FileAccess)])
    func `a file open's access comes from the kernel's read and write flags`(flags: Int32, access: FileAccess) {
        #expect(FileAccess.from(flags: flags) == access)
    }
}
