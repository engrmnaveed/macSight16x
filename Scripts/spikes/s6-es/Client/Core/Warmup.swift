// SPDX-License-Identifier: Apache-2.0

#if SWIFT_PACKAGE
    @testable import S6Shared
#endif

/// Makes, before any client subscribes, every table that Swift makes on first use: each enumeration's list of cases and
/// each classifier's constants. Made in a handler instead, the first message of a kind would allocate and take the
/// runtime's lock for it (P2-4). The state's own tables are made in full when the state is.
enum Warmup {
    /// Touches every lazily made table, and gives back how many entries it touched, so that a test can tell it reached
    /// them all.
    @discardableResult
    static func run() -> Int {
        var touched = 0
        for type in ReportEnumerations.all {
            touched += cases(of: type)
        }
        // The system's small enumerations keep their tables private; one look-up makes each.
        let fixed: [Int] = [
            PermissionChangeType.from(raw: 0).position, AuthorizationRight.from(raw: 0).position,
            AuthorizationReason.from(raw: 0).position, IdentityType.from(raw: 0).position,
            StartupItemType.from(raw: 0).position, NewClientOutcome.from(raw: 0).position,
            OwnerBucket.from(uid: OwnerBucket.nobodyNumber).position,
            FileAccess.from(flags: FileAccess.readFlag).position,
        ]
        touched += fixed.count
        touched += PermissionClassifier.names.count
        touched += SubjectClassifier.terminalBundleID.isEmpty ? 0 : 1
        touched += BrowserSigning.all.count
        touched += WatchList.entries.count + WatchList.paths.count
        touched += HomeFolder.usersFolder.isEmpty ? 0 : 1
        touched += AllowedEvents.processes.count + AllowedEvents.files.count
        touched += SequenceGapCounter.largestGap == 0 ? 0 : 1
        touched += EventKind.of(systemEvent: EventKind.fileOpen.systemEvent) == nil ? 0 : 1
        return touched
    }

    /// How many entries `run` touches, worked out apart from it for the test.
    static var expected: Int {
        ReportEnumerations.all.reduce(0) { $0 + cases(of: $1) } + 8 + PermissionClassifier.names.count + 1
            + BrowserSigning.all.count + WatchList.entries.count + WatchList.paths.count + 1
            + AllowedEvents.processes.count + AllowedEvents.files.count + 1 + 1
    }

    private static func cases<Kind: ReportEnum>(of _: Kind.Type) -> Int {
        Kind.ordered.count
    }
}
