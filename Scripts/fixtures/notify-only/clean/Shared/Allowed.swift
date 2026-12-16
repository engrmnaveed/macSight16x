// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// Near misses for Scripts/check-notify-only: domain words and our own names that look like refused ones and are not.
// Nothing in this file is marked, and the check must find nothing in it. This file is never built: no target or
// package includes Scripts/fixtures.

import Foundation

// A kind of file access, named read and write: a declaration, and members after a dot.
enum FileAccess: String {
    case read, write, readWrite, neither

    static func from(flags: Int32) -> Self {
        flags & 0x1 == 0 ? .write : .read
    }
}

// Our own method called write, declared and called as a member; a variable named like a C function, passed on.
protocol ReportSink {
    func write(_ bytes: [UInt8]) -> Bool
}

struct Counter {
    let sink: any ReportSink
    let system: Int

    init(sink: any ReportSink, system seam: Int) {
        self.sink = sink
        self.system = seam
    }

    func save(_ bytes: [UInt8], access: FileAccess) -> Bool {
        let opened = access == .read ? 1 : 0
        return note(access: access, opened: opened) && sink.write(bytes)
    }

    func note(access: FileAccess, opened: Int) -> Bool {
        opened >= 0 && access != .neither
    }
}

// A fork is an event kind and a call on our own table, never the system's fork.
enum MessageBody {
    case fork(parent: Int, child: Int)
    case fileOpen(access: FileAccess)
}

struct Lineage {
    mutating func fork(parent: Int, child: Int) {
        _ = (parent, child)
    }

    mutating func count(_ body: MessageBody) {
        switch body {
        case let .fork(parent, child):
            self.fork(parent: parent, child: child)
        case let .fileOpen(access):
            _ = access.rawValue
        }
    }
}

// Raw values read, and declared; bytes read through a buffer that cannot write.
struct Version {
    let rawValue: UInt32

    func first(of bytes: [UInt8]) -> UInt32 {
        UInt32(bytes.withUnsafeBytes { $0.first ?? 0 }) + rawValue
    }
}

// Words in prose that are not calls: the handler reads a message, a write was cut short by a signal, and every
// enumeration's cases print as fixed text. The system's types may be named (es_tcc_authorization_right_t).
