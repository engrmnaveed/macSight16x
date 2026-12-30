// SPDX-License-Identifier: Apache-2.0

import Foundation

/// `/bin/cat`, which every Mac has, with a signature written by hand in place of Apple's: `codesign` makes none that
/// macOS cannot read. No identity signs anything, and no keychain is asked.
///
/// **It is started by `HandSignedRunTests` and by no other test,** which says why.
///
/// A signature is a code directory, which names the program and holds a hash of each of its pages, and a certificate
/// part, which says who signed that directory (`<kern/cs_blobs.h>` in the SDK's Kernel framework). The hashes are the
/// ones that Apple's has: the program's own bytes are not touched, so they stay true.
struct HandSigned {
    struct NotAsExpected: Error {}

    let identifier: String
    var team: String?
    /// Whether the directory says that the program is part of macOS, as anybody can write.
    var saysMacOS = false
    /// Makes the certificate part for a code directory.
    let certificatePart: (Data) throws -> Data

    /// The program, for every kind of processor it has a half for.
    func program() throws -> Data {
        var program = try Data(contentsOf: URL(filePath: "/bin/cat"))
        // `<mach-o/fat.h>`: the number of halves, and 20 bytes for each, its offset among them.
        let halves = program.big(0) == 0xCAFE_BABE ? (0 ..< program.big(4)).map { program.big(16 + 20 * $0) } : [0]
        for half in halves {
            // `<mach-o/loader.h>`: 32 bytes of header, and then the commands. `LC_CODE_SIGNATURE` is 0x1D.
            var command = half + 32
            for _ in 0 ..< program.little(half + 16) where program.little(command) != 0x1D {
                command += program.little(command + 4)
            }
            guard program.little(command) == 0x1D else { throw NotAsExpected() }
            let (start, size) = (half + program.little(command + 8), program.little(command + 12))
            let signature = try signature(inPlaceOf: Data(program[start ..< start + size]))
            guard signature.count <= size else { throw NotAsExpected() }
            program.replaceSubrange(start ..< start + size, with: signature + Data(count: size - signature.count))
        }
        return program
    }

    /// Writes the program to a file that can be run.
    func write(to file: URL) throws {
        try program().write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
    }

    /// The whole signature: an index of its two parts, and the parts.
    private func signature(inPlaceOf old: Data) throws -> Data {
        let index = (0 ..< old.big(8)).map { (slot: old.big(12 + 8 * $0), offset: old.big(16 + 8 * $0)) }
        guard let place = index.first(where: { $0.slot == 0 })?.offset else { throw NotAsExpected() }
        let directory = try directory(inPlaceOf: Data(old[place ..< place + old.big(place + 4)]))
        let certificates = try Self.blob(0xFADE_0B01, certificatePart(directory))
        let parts = [2, 0, 28, 0x10000, 28 + directory.count].map(Data.init(big:)).reduce(Data(), +)
        return Self.blob(0xFADE_0CC0, parts + directory + certificates)
    }

    /// The code directory with another identifier and team, not ad hoc, and with the hashes of the pages alone.
    private func directory(inPlaceOf old: Data) throws -> Data {
        let hashes = old[old.big(16) ..< old.big(16) + old.big(28) * Int(old[36])]
        var directory = Data(old[..<old.big(20)])
        // From version 0x20200 on a directory has room for a team.
        guard directory.big(8) >= 0x20200 else { throw NotAsExpected() }
        let names = Data(identifier.utf8) + [0] + (team.map { Data($0.utf8) + [0] } ?? Data())
        let start = directory.count
        directory.put(start + names.count + hashes.count, at: 4)
        directory.put(0, at: 12)
        directory.put(start + names.count, at: 16)
        directory.put(0, at: 24)
        directory[38] = saysMacOS ? 1 : 0
        directory.put(team == nil ? 0 : start + identifier.utf8.count + 1, at: 48)
        return directory + names + hashes
    }

    private static func blob(_ magic: Int, _ content: Data) -> Data {
        Data(big: magic) + Data(big: content.count + 8) + content
    }
}

private extension Data {
    init(big number: Int) {
        self = Swift.withUnsafeBytes(of: UInt32(number).bigEndian) { Data($0) }
    }

    func big(_ offset: Int) -> Int {
        self[offset ..< offset + 4].reduce(0) { $0 << 8 | Int($1) }
    }

    func little(_ offset: Int) -> Int {
        self[offset ..< offset + 4].reversed().reduce(0) { $0 << 8 | Int($1) }
    }

    mutating func put(_ number: Int, at offset: Int) {
        replaceSubrange(offset ..< offset + 4, with: Data(big: number))
    }
}
