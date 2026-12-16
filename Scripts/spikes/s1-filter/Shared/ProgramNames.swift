// SPDX-License-Identifier: Apache-2.0

import Foundation

// Which programs the `chrome` bucket's flows came from (piece E2). At a session on the test Mac that bucket held flows
// though Chrome was never opened, and its rule is one folder (`/Applications/Google Chrome.app/`), so a count per rule
// cannot tell the programs in it apart. Each program in that folder is a file of its own, so the report names them by
// the last component of the path the background reader already reads and classifies: no other read, no system call.
//
// The name is observed data, and the one piece of text a report holds that is not a fixed case name. It is kept for
// that bucket alone, cut to 32 bytes, at most 16 names, and written into the report with every byte outside a fixed set
// of characters replaced (`ObservedName`). It is never logged. Only the background reader and the pass once a second
// touch it, off the hot path, behind the `identification` lock, which `handleNewFlow` and the data callbacks never
// take.

/// The name of the file a process runs: the last component of its executable path, cut to `capacity` bytes. Held
/// inline, in memory only.
struct ProgramName: Sendable, Equatable {
    static let capacity = 32

    private var bytes = InlineArray<32, UInt8>(repeating: 0)
    /// How many bytes it holds.
    private(set) var count = 0
    /// Whether the name was longer than `capacity`, and was cut.
    private(set) var cut = false

    /// The name of the program at a path given as its bytes: its last component, cut to `capacity` bytes. Reads the
    /// path in place, within its bounds, and allocates nothing.
    static func of(_ path: UnsafeBufferPointer<UInt8>) -> ProgramName {
        var name = ProgramName()
        for byte in PathText.lastComponent(of: path) {
            guard name.count < capacity else {
                name.cut = true
                break
            }
            name.bytes[name.count] = byte
            name.count += 1
        }
        return name
    }

    /// Whether two names are the same bytes, cut or not alike.
    static func == (left: ProgramName, right: ProgramName) -> Bool {
        guard left.count == right.count, left.cut == right.cut else {
            return false
        }
        return (0 ..< left.count).allSatisfy { left.bytes[$0] == right.bytes[$0] }
    }

    /// The name's bytes. Allocates; never called on the hot path.
    var held: [UInt8] {
        (0 ..< count).map { bytes[$0] }
    }
}

/// Where a process's program name is in the table (`ProgramNames`), carried in its `PathClass` so that the flow-time
/// cache and the pass find it without the name: none, a place in the table, or no room.
struct ProgramSlot: Sendable, Equatable {
    let value: UInt8

    /// The process is not in the named bucket, or its class came with no name.
    static let unnamed = ProgramSlot(value: 0)
    /// The process is in the named bucket, but the table was full when it was named.
    static let noRoom = ProgramSlot(value: UInt8.max)

    /// The slot of a place in the table.
    static func at(_ index: Int) -> ProgramSlot {
        ProgramSlot(value: UInt8(clamping: index + 1))
    }

    /// The place in the table, or `nil` for `unnamed` and `noRoom`.
    var index: Int? {
        value >= 1 && Int(value) <= ProgramNames.capacity ? Int(value) - 1 : nil
    }
}

/// The names of the programs of the one bucket the report names programs in, with the flows and processes counted
/// under each since the last reset. Inside `IdentificationState`, behind its lock. The names stay for the filter's
/// life, since the caches carry their places; a reset sets only the counts back to zero.
struct ProgramNames {
    /// The bucket whose programs are named: the one whose rule is a single folder holding several programs.
    static let bucket = PathBucket.chrome
    static let capacity = 16

    private var names = InlineArray<16, ProgramName>(repeating: ProgramName())
    private(set) var used = 0
    private var flows = InlineArray<16, UInt64>(repeating: 0)
    private var processes = InlineArray<16, UInt64>(repeating: 0)
    /// The bucket's flows and new processes whose name found no room, and those whose class came with no name.
    private(set) var flowsNotNamed: UInt64 = 0
    private(set) var processesNotNamed: UInt64 = 0

    /// The slot of a confirmed process's name: its place in the table, a new place, or `noRoom`; `unnamed` when the
    /// process is not in the named bucket or has no name.
    mutating func slot(for name: ProgramName?, in bucket: PathBucket) -> ProgramSlot {
        guard bucket == Self.bucket, let name else {
            return .unnamed
        }
        for index in 0 ..< used where names[index] == name {
            return .at(index)
        }
        guard used < Self.capacity else {
            return .noRoom
        }
        names[used] = name
        used += 1
        return .at(used - 1)
    }

    /// Counts a flow of the named bucket under its program, and its process when it is new in the bucket.
    mutating func count(_ slot: ProgramSlot, newProcess: Bool) {
        guard let index = slot.index, index < used else {
            flowsNotNamed &+= 1
            processesNotNamed &+= newProcess ? 1 : 0
            return
        }
        flows[index] &+= 1
        processes[index] &+= newProcess ? 1 : 0
    }

    /// Sets the counts back to zero. The names stay.
    mutating func resetCounters() {
        flows = InlineArray<16, UInt64>(repeating: 0)
        processes = InlineArray<16, UInt64>(repeating: 0)
        flowsNotNamed = 0
        processesNotNamed = 0
    }

    /// The names and their counts as a report holds them. Allocates; off the hot path.
    var report: ProgramNamesRecord {
        ProgramNamesRecord(
            named: (0 ..< used).map { index in
                ProgramCount(
                    name: ObservedName(names[index].held),
                    nameCut: names[index].cut,
                    flows: flows[index],
                    processes: processes[index]
                )
            },
            flowsNotNamed: flowsNotNamed,
            processesNotNamed: processesNotNamed
        )
    }
}

/// Observed text as a report may hold it, in its one place (the program names of the `chrome` bucket): at most 32
/// bytes, and only letters, digits, the space and `.`, `_`, `-`, `(`, `)`, `+` and `?`; every other byte becomes `?`.
/// It is written as a plain string, and read back through the same limits, so that a report the host decodes holds no
/// more.
struct ObservedName: Codable, Sendable, Equatable {
    static let capacity = ProgramName.capacity

    let text: String

    /// The name of these bytes: the first `capacity`, each outside the fixed set replaced by `?`.
    init(_ bytes: some Sequence<UInt8>) {
        let kept = bytes.prefix(Self.capacity).map { Self.allowed($0) ? $0 : UInt8(ascii: "?") }
        text = String(bytes: kept, encoding: .ascii) ?? ""
    }

    init(from decoder: any Decoder) throws {
        let written = try decoder.singleValueContainer().decode(String.self)
        self.init(written.utf8)
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }

    /// Whether a byte is one of the fixed set a name may keep.
    static func allowed(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "a") ... UInt8(ascii: "z"), UInt8(ascii: "A") ... UInt8(ascii: "Z"),
             UInt8(ascii: "0") ... UInt8(ascii: "9"), UInt8(ascii: " "), UInt8(ascii: "."), UInt8(ascii: "_"),
             UInt8(ascii: "-"), UInt8(ascii: "("), UInt8(ascii: ")"), UInt8(ascii: "+"), UInt8(ascii: "?"):
            true
        default:
            false
        }
    }
}

/// One program of the `chrome` bucket in a report: its name, whether the name was cut, and the bucket's flows and
/// distinct processes counted under it since the last reset.
struct ProgramCount: ReportRecord {
    var name: ObservedName
    var nameCut: Bool
    var flows: UInt64 = 0
    var processes: UInt64 = 0
}

/// The programs of the `chrome` bucket in a report (piece E2).
struct ProgramNamesRecord: ReportRecord {
    /// Every name seen since the filter started, at most 16, in the order first seen, with the counts since the last
    /// reset (zero for a program that made no flow since).
    var named: [ProgramCount] = []
    /// The bucket's flows, and its processes new since the last reset, whose name found the table full, or whose
    /// class came with no name.
    var flowsNotNamed: UInt64 = 0
    var processesNotNamed: UInt64 = 0
}
