// SPDX-License-Identifier: Apache-2.0

@testable import SightPolicy
import Testing

/// The checks that need only the directory's counts come before anything is read or allocated for a section: each
/// case breaks such a count and a record the old order would have read first, and must be refused for the count.
@Suite("Table decoder: counts checked before records are read")
struct TableDecoderOrderTests {
    /// The smallest table: macOS, paused.
    static var smallest: Patch {
        Patch(TableEncoder.encode(.onlyMacOSPaused()))
    }

    @Test func `the smallest table is read`() {
        #expect(Self.smallest.refusal == nil)
    }

    @Test func `more strings than records could refer to are refused before any string is read`() {
        let good = [TableString.Kind.serviceKey.rawValue, 2] + Array("aa".utf8)
        let bad = [9, 2] + Array("ab".utf8)
        // Three strings where at most two could be referred to: one actor's two.
        var patch = Self.smallest
        let pool = good + good + bad
        patch.insert(pool, into: .strings, at: patch.section(.strings).offset, added: pool.count)
        #expect(patch.refusal == .notReferenced(.strings))
        // Two, which could be: the string of no kind is then what is refused.
        var two = Self.smallest
        two.insert(good + bad, into: .strings, at: two.section(.strings).offset, added: good.count + bad.count)
        #expect(two.refusal == .stringNotValid)
    }

    @Test func `more services than classes are refused before any service is read`() {
        var patch = Self.smallest
        patch.insert(
            [UInt8](repeating: 0xFF, count: 28),
            into: .services,
            at: patch.section(.services).offset,
            added: 1
        )
        #expect(patch.refusal == .notReferenced(.services))
    }

    @Test func `more actors than records could refer to are refused before any actor is read`() {
        var patch = Self.smallest
        patch.insert([UInt8](repeating: 0xFF, count: 12), into: .actors, at: patch.section(.actors).offset, added: 1)
        #expect(patch.refusal == .notReferenced(.actors))
    }

    @Test func `entry counts that do not add up are refused before any entry is read`() {
        let patch = Patch()
        let scope = patch.record(.scopes, patch.codingScope)
        #expect(Patch.sealed { patch in
            patch.set32(scope + 40, patch.u32(scope + 40) + 1)
            patch.set8(patch.record(.nameEntries, 0) + 4, 9)
        } == .entryCountsWrong)
    }
}
