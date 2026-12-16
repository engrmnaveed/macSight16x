// SPDX-License-Identifier: Apache-2.0

/// One permission change, made of fixed cases only: never the service's text, the subject or who made it.
struct PermissionChangeRecord: ReportRecord {
    /// Minutes since the client started.
    var minute: UInt64 = 0
    var kind = PermissionKind.other
    var serviceForm = ServiceForm.unmatched
    var subject = SubjectBucket.other
    var identityType = IdentityType.other
    var change = PermissionChangeType.unknown
    var right = AuthorizationRight.unknown
    var reason = AuthorizationReason.noReason
    /// Who made the change, and the process responsible for it.
    var instigator = ProcessBucket.absent
    var responsible = ProcessBucket.absent
}

/// One startup item added or removed, made of fixed cases only: never the item's location, its app or its owner.
struct StartupItemRecord: ReportRecord {
    var minute: UInt64 = 0
    var added = true
    var itemType = StartupItemType.other
    var legacy = false
    var managed = false
    var owner = OwnerBucket.account
    var instigator = ProcessBucket.absent
    /// The app process that registered the item, by bucket.
    var app = ProcessBucket.absent
    /// The item is attributed to an app.
    var attributedToApp = false
    /// The event gave a program for the item.
    var hasProgram = false
}

/// File opens of one watch-list entry, with one access, by one kind of opener.
struct FileOpenCell: ReportRecord {
    var target = WatchTarget.notOnList
    var access = FileAccess.neither
    var opener = ProcessBucket.absent
    var opens: UInt64 = 0
}

/// One event kind over the whole run.
struct KindRecord: ReportRecord {
    var kind = EventKind.processStart
    var client = ClientRole.processes
    var events: UInt64 = 0
    /// Events lost, from the kind's sequence numbers.
    var lost: UInt64 = 0
    var notAscending: UInt64 = 0
    /// Messages of a version that carries no per-kind sequence number.
    var withoutSequence: UInt64 = 0
    var handling = HistogramRecord()
}

/// A count per case of a fixed enumeration, for the outcomes a client's start can have.
struct OutcomeCount: ReportRecord {
    var outcome = NewClientOutcome.other
    var count: UInt64 = 0
}

/// A count per setup step the system refused.
struct SetupRefusalCount: ReportRecord {
    var step = SetupStep.subscribe
    var count: UInt64 = 0
}

/// One client over the whole run.
struct ClientRecord: ReportRecord {
    var client = ClientRole.processes
    /// Every answer to a request for a new client, counted by outcome, all outcomes listed.
    var startOutcomes: [OutcomeCount] = []
    var setupRefusals: [SetupRefusalCount] = []
    /// New starts marked in the client's sequence counters.
    var newStarts: UInt64 = 0
    /// Events lost, from the client's sequence numbers.
    var lost: UInt64 = 0
    var notAscending: UInt64 = 0
    /// Messages of a version that carries no per-client sequence number.
    var withoutSequence: UInt64 = 0
    /// The first message after the client's first start.
    var firstMessage: ClockRecord?
}

/// A list of fixed length: made with room for `capacity` items, it takes items until full and then counts what it
/// could not keep. Appending allocates nothing.
struct BoundedLog<Element: Sendable & Equatable>: Sendable, Equatable {
    let capacity: Int
    private(set) var items: [Element] = []
    private(set) var notKept: UInt64 = 0

    init(capacity: Int) {
        self.capacity = max(0, capacity)
        items.reserveCapacity(self.capacity)
    }

    /// Keeps the item if there is room, and says whether it did.
    @discardableResult
    mutating func append(_ item: Element) -> Bool {
        guard items.count < capacity else {
            notKept &+= 1
            return false
        }
        items.append(item)
        return true
    }
}

/// File opens by watch target, access and opener: a fixed grid of counts, made in full at start.
struct FileOpenGrid: Sendable, Equatable {
    private static let accesses = FileAccess.ordered.count
    private static let openers = ProcessBucket.ordered.count
    private var counts = Array(
        repeating: UInt64(0),
        count: WatchTarget.ordered.count * FileAccess.ordered.count * ProcessBucket.ordered.count
    )

    private static func cell(_ target: WatchTarget, _ access: FileAccess, _ opener: ProcessBucket) -> Int {
        (target.position * accesses + access.position) * openers + opener.position
    }

    mutating func add(target: WatchTarget, access accessed: FileAccess, opener: ProcessBucket) {
        counts[Self.cell(target, accessed, opener)] &+= 1
    }

    func opens(target: WatchTarget, access accessed: FileAccess, opener: ProcessBucket) -> UInt64 {
        counts[Self.cell(target, accessed, opener)]
    }

    /// The cells that are not zero. Allocates; never called in the handler.
    var cells: [FileOpenCell] {
        var result: [FileOpenCell] = []
        for target in WatchTarget.ordered {
            for access in FileAccess.ordered {
                for opener in ProcessBucket.ordered {
                    let opens = opens(target: target, access: access, opener: opener)
                    if opens != 0 {
                        result.append(FileOpenCell(target: target, access: access, opener: opener, opens: opens))
                    }
                }
            }
        }
        return result
    }
}
