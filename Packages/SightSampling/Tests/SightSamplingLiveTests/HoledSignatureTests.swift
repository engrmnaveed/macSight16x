// SPDX-License-Identifier: Apache-2.0

import Foundation
import Security
@testable import SightSamplingLive
import Testing

/// What is read of a signed file that is being written over, with some of its bytes still missing: zeros, or what the
/// file before it had there. A browser's own file can be read so while the browser runs, and then name another team
/// than its own, or none (docs/engineering/store.md §15.9).
///
/// This holds that whatever it names, it is never confirmed for the program that runs. What follows for a program in a
/// browser's place is `BrowserPlaceRuleTests`' in SightFlows, with the same names.
///
/// The files are the tests' own, and so is the certificate. **They are read and never started,** and none has the right
/// to run. No certificate of Apple's was tried, nor a program that runs while its file is so.
@Suite(
    .tags(.live), .timeLimit(.minutes(10)),
    .enabled(if: FileManager.default.isExecutableFile(atPath: MadeCertificates.tool), "needs openssl")
)
struct HoledSignatureTests {
    private static let team = "EXAMPLETM1"

    /// What a file names for the team, beside its own.
    enum Named: Hashable {
        case itsOwn, none, empty
        case itsBeginning, partOfIdentifier, another
    }

    private static func named(_ text: String?, identifier: String) -> Named {
        switch text {
        case nil: .none
        case "": .empty
        case team: .itsOwn
        case let text? where team.hasPrefix(text): .itsBeginning
        case let text? where identifier.hasSuffix(text): .partOfIdentifier
        default: .another
        }
    }

    /// A hole of each size at every byte from the start of the signature to past the team's text: over the text's end,
    /// over its start, over the place that says where it is, and over all else there. The team's place takes two bytes
    /// where the identifier is long.
    ///
    /// One hole makes the file say that it was signed ad hoc, and a file that says so is sound by itself. But its code
    /// directory is another then. Of a program that runs the system compares that with what runs before it says that a
    /// signature holds, and the reader leaves the program unread (`LiveSigningReaderTests`, "a running copy whose file
    /// is signed again on disk…").
    @Test(arguments: ["com.example.browser", "com.example." + String(repeating: "browser.", count: 22) + "x"])
    func `a signed file with a hole in it is never confirmed for what runs, whatever team it then names`(
        identifier: String
    ) throws {
        let certificates = try MadeCertificates()
        defer { certificates.remove() }
        try certificates.make("own", MadeCertificates.forCode)
        let whole = try HandSigned(identifier: identifier, team: Self.team) { try certificates.sign($0, by: "own") }
            .program()
        let file = certificates.folder.appending(path: "read-only")
        func read(_ content: Data) throws -> AppleAnchorCheck.Signature? {
            try content.write(to: file)
            return AppleAnchorCheck.app(at: file)?.signature
        }
        let own = try #require(try read(whole))
        #expect(own.teamIdentifier == Self.team && own.identifier == identifier)
        let directory = try #require(Self.directoryHash(of: file))

        // The program has a half for each kind of processor, and each half a signature. All get the same hole.
        let names = Data(identifier.utf8) + [0] + Data(Self.team.utf8) + [0]
        let places = Self.places(of: names, in: whole)
        #expect(!places.isEmpty)
        var found: Set<Named> = []
        // The signature's index and the fixed part of its directory lie before the names: 116 bytes on macOS 27.
        for start in -120 ..< names.count + 8 {
            for (size, older) in [(1, nil), (12, nil), (100, nil), (1, -16), (4, -16)] as [(Int, Int?)] {
                var content = whole
                for place in places {
                    let hole = place + start ..< place + start + size
                    let filling = older.map { Data(whole[hole.lowerBound + $0 ..< hole.upperBound + $0]) }
                    content.replaceSubrange(hole, with: filling ?? Data(count: size))
                }
                guard content != whole, let read = try read(content), read != own else { continue }
                let isConfirmed = read.validity == .anchoredToApple || read.validity == .validWithoutAppleAnchor
                #expect(!isConfirmed || Self.directoryHash(of: file) != directory, "a hole of \(size) at \(start)")
                #expect(!isConfirmed || read.isAdHoc, "a hole of \(size) at \(start)")
                found.insert(Self.named(read.teamIdentifier, identifier: identifier))
            }
        }
        // Else it would hold of nothing.
        #expect(found.isSuperset(of: [.none, .empty, .itsBeginning, .another]), "\(found)")
        #expect(found.contains(.partOfIdentifier) || identifier.count < 160, "\(found)")
    }

    /// What the system knows a file's code directory by, and compares with what the kernel has of the running code.
    private static func directoryHash(of file: URL) -> Data? {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(file as CFURL, [], &code) == errSecSuccess, let code else { return nil }
        return try? AppleAnchorCheck.information(of: code).get()[kSecCodeInfoUnique] as? Data
    }

    private static func places(of names: Data, in program: Data) -> [Int] {
        var places: [Int] = []
        while let next = program.range(of: names, in: (places.last.map { $0 + 1 } ?? 0) ..< program.count) {
            places.append(next.lowerBound)
        }
        return places
    }
}
