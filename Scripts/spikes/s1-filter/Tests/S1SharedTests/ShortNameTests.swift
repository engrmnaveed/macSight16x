// SPDX-License-Identifier: Apache-2.0

import Darwin
@testable import S1Shared
import Testing

/// The class of a process's short name: exact names only, read up to the first zero byte and never past the field.
struct ShortNameTests {
    /// A name as the start read gives it: in a field of `MAXCOMLEN` bytes, followed by zero bytes.
    private static func field(_ name: String) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: Int(MAXCOMLEN))
        for (index, byte) in name.utf8.prefix(bytes.count).enumerated() {
            bytes[index] = byte
        }
        return bytes
    }

    @Test(arguments: [
        ("curl", ShortName.curl), ("dscacheutil", .dscacheutil), ("networkQuality", .networkQuality), ("git", .git),
        ("git-remote-http", .git), ("git-remote-https", .git),
        ("", .other), ("cur", .other), ("curl2", .other), ("Curl", .other), ("networkquality", .other),
        ("gitk", .other), ("git-remote-ftp", .other), ("mDNSResponder", .other),
    ] as [(String, ShortName)])
    func `a short name is classed by its exact bytes`(name: String, expected: ShortName) {
        #expect(Self.field(name).withUnsafeBytes { ShortName.of($0) } == expected)
    }

    @Test func `bytes after the first zero are not read, and a name that fills the field is read whole`() {
        var bytes = Self.field("curl")
        bytes.replaceSubrange(5 ..< 9, with: Array("2git".utf8))
        #expect(bytes.withUnsafeBytes { ShortName.of($0) } == .curl)
        // A field of 16 bytes and no zero: all 16 are the name.
        #expect(Array("git-remote-https".utf8).withUnsafeBytes { ShortName.of($0) } == .git)
        // Only the bytes given are read: the same name cut short is another.
        let cut = Array("git-remote-https".utf8)
        #expect(cut.withUnsafeBytes { ShortName.of(UnsafeRawBufferPointer(rebasing: $0[0 ..< 14])) } == .other)
        #expect([UInt8]().withUnsafeBytes { ShortName.of($0) } == .other)
    }

    @Test func `this process's start read gives the same start each time, and a class`() {
        let read = ProcessReader.startAndName(of: getpid())
        #expect(read.start == ProcessReader.startAndName(of: getpid()).start)
        #expect(read.name == .other)
        #expect(ProcessReader.startAndName(of: 999_999_999) == StartRead(start: .failed(errno: ESRCH), name: .notRead))
    }
}
