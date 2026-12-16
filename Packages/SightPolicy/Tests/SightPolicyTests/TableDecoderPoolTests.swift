// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightPolicy
import Testing

/// The string pool at its edges: a reference one past the last string from every kind of record that refers to one,
/// a name only in the observed form where the written form is needed, a length that runs one past the pool, a string
/// of 255 bytes, and a pool of exactly 1 MiB. Each is refused, or read, with the refusal it had before the pool was
/// held as one run of bytes.
@Suite("Table decoder: the string pool")
struct TableDecoderPoolTests {
    /// The fixture's bytes with one string reference, at `field` of a record, set to `value`.
    static func referring(
        _ section: TableSection,
        field: Int,
        to value: UInt32,
        where chosen: (Patch, Int) -> Bool
    ) throws -> TableRefusal? {
        var patch = Patch()
        let record = try #require((0 ..< patch.section(section).count).first { chosen(patch, $0) })
        patch.set32(patch.record(section, record) + field, value)
        patch.seal()
        return patch.refusal
    }

    @Test func `a reference one past the last string is refused, from every kind of record that refers to one`()
        throws
    {
        let past = UInt32(Patch().strings.count)
        let agent = TableActor.Kind.agent.rawValue
        let app = TableActor.Kind.app.rawValue
        // An agent's key; an app's team and signing identifier.
        #expect(try Self.referring(.actors, field: 4, to: past) { $0.u8($0.record(.actors, $1)) == agent }
            == .referenceNotValid(.actors))
        #expect(try Self.referring(.actors, field: 4, to: past) { $0.u8($0.record(.actors, $1)) == app }
            == .referenceNotValid(.actors))
        #expect(try Self.referring(.actors, field: 8, to: past) { $0.u8($0.record(.actors, $1)) == app }
            == .referenceNotValid(.actors))
        // A service's key and category; a class's name.
        #expect(try Self.referring(.services, field: 0, to: past) { _, _ in true } == .referenceNotValid(.services))
        #expect(try Self.referring(.services, field: 4, to: past) { _, _ in true } == .referenceNotValid(.services))
        #expect(try Self.referring(.classes, field: 8, to: past) { $0.u8($0.record(.classes, $1)) == 1 }
            == .referenceNotValid(.classes))
        // A name entry's name; a category's and a service's key in a group entry.
        #expect(try Self.referring(.nameEntries, field: 0, to: past) { _, _ in true }
            == .referenceNotValid(.nameEntries))
        for kind in [TableGroupEntry.Kind.category, .service] {
            #expect(try Self.referring(.groupEntries, field: 0, to: past) {
                $0.u8($0.record(.groupEntries, $1) + 4) == kind.rawValue
            } == .referenceNotValid(.groupEntries), "\(kind)")
        }
        // A grant's host; a known service, registrable domain and exact host.
        #expect(try Self.referring(.grants, field: 56, to: past) { $0.u8($0.record(.grants, $1) + 19) == 1 }
            == .referenceNotValid(.grants))
        for kind in [TableKnownName.Kind.service, .registrableDomain, .host] {
            #expect(try Self.referring(.knownNames, field: 8, to: past) {
                $0.u8($0.record(.knownNames, $1) + 4) == kind.rawValue
            } == .referenceNotValid(.knownNames), "\(kind)")
        }
        // The largest reference there is.
        #expect(try Self.referring(.nameEntries, field: 0, to: .max) { _, _ in true }
            == .referenceNotValid(.nameEntries))
    }

    @Test func `a name only in the observed form is refused where the written form is needed`() throws {
        // `build_cache.example` is a name this Mac reached; no entry, grant or class may name it.
        let patch = Patch()
        let observed = try UInt32(#require(patch.place(of: .name, "build_cache.example")))
        #expect(try Self.referring(.nameEntries, field: 0, to: observed) { _, _ in true }
            == .referenceNotValid(.nameEntries))
        #expect(try Self.referring(.classes, field: 8, to: observed) { $0.u8($0.record(.classes, $1)) == 1 }
            == .referenceNotValid(.classes))
        #expect(try Self.referring(.grants, field: 56, to: observed) { $0.u8($0.record(.grants, $1) + 19) == 1 }
            == .referenceNotValid(.grants))
    }

    @Test func `a length that runs one past the pool is refused, wherever the string is`() {
        let strings = Patch().strings
        let end = Patch().section(.strings).offset + Patch().section(.strings).count
        var tried = 0
        for string in strings {
            // The length that ends the string one byte past the pool, where a length byte can hold it.
            let length = end + 1 - (string.offset + 2)
            guard length <= 255 else { continue }
            tried += 1
            #expect(Patch.sealed { $0.set8(string.offset + 1, UInt8(length)) } == .stringNotValid, "\(string.offset)")
        }
        #expect(tried >= 3)
    }

    @Test func `a signing identifier of 255 bytes is held whole, and reads as itself`() throws {
        let identifier = "com.example." + String(repeating: "a", count: 255 - 12)
        let app = try AppSignature(team: "EXAMPLETM8", signingIdentifier: identifier)
        var policy = TableFixture.policy
        policy.paused.actors.append(.app(signature: app))
        let table = try TableFixture.compiler.compile(policy)
        let patch = Patch(TableEncoder.encode(table))
        let place = try #require(patch.place(of: .signingIdentifier, identifier))
        #expect(patch.strings[place].bytes.count == 255)
        #expect(patch.u8(patch.strings[place].offset + 1) == 255)
        #expect(try TableDecoder.decode(patch.bytes) == table)
    }

    @Test func `every string read through the pool is the string the bytes hold, for random tables`() throws {
        for seed in FuzzRun(defaultCount: 100).seeds {
            let compiled = try RandomInputs(seed: seed).compile()
            let bytes = TableEncoder.encode(compiled)
            let decoded = try TableDecoder.decode(bytes)
            // The pool as the bytes hold it, read by the tests' own walk.
            let held = Patch(bytes).strings
            for pool in [compiled.pool, decoded.pool] {
                #expect(pool.count == held.count, "seed \(seed)")
                #expect(pool.byteCount == Patch(bytes).section(.strings).count, "seed \(seed)")
                for (place, string) in held.enumerated() where place < pool.count {
                    #expect(pool.kind(place).rawValue == string.kind, "seed \(seed), string \(place)")
                    #expect(pool.length(place) == string.bytes.count, "seed \(seed), string \(place)")
                    #expect(pool.bytes(place).elementsEqual(string.bytes), "seed \(seed), string \(place)")
                }
            }
        }
    }

    /// A decoded table of this Mac's known services, one string each, with every agent paused.
    static func decodedKnownServices(_ count: Int) throws -> DecisionTable {
        var policy = CompileCase.policy()
        policy.paused.allAgents = true
        let known = try Set((0 ..< count).map { try KnownDestination.service(ServiceKey("service-\($0)")) })
        let table = try TableHistoryTests.compiler.compile(
            policy,
            history: DestinationHistory(byActor: [:], onThisMac: known, usualUpload: [:])
        )
        return try TableDecoder.decode(TableEncoder.encode(table))
    }

    @Test func `the heap blocks a decoded table holds do not grow with the number of its strings`() throws {
        let few = try Self.decodedKnownServices(10)
        let many = try Self.decodedKnownServices(5000)
        #expect(few.pool.count == 10 && many.pool.count == 5000)
        // The same sections hold records in both, so the same arrays: none for each string.
        #expect(HeapArrays.count(in: many) == HeapArrays.count(in: few))
        #expect(HeapArrays.count(in: many.pool) == 2)
    }

    @Test func `a decoded pool holds one run of exactly its strings' bytes, of its own, and nothing else`() throws {
        let random = try (0 ..< 20).map { try TableEncoder.encode(RandomInputs(seed: $0).compile()) }
        for (index, bytes) in ([TableFixture.bytes] + random).enumerated() {
            let pool = try TableDecoder.decode(bytes).pool
            // The strings' bytes and nothing more: no kind or length between them, nothing of the input around them.
            #expect(pool.run.count == pool.byteCount - 2 * pool.count, "table \(index)")
            #expect(pool.run == Patch(bytes).strings.flatMap(\.bytes), "table \(index)")
            // Copied once into storage of its own, not a view that keeps the input.
            let input = bytes.withUnsafeBufferPointer { $0.baseAddress }
            pool.run.withUnsafeBufferPointer { #expect($0.baseAddress != input, "table \(index)") }
            // The pool stores the run, the words and its size, and nothing else: no block of any type for a string.
            let stored = Mirror(reflecting: pool).children
            #expect(stored.map(\.label) == ["run", "words", "byteCount"], "table \(index)")
            #expect(stored.map { $0.value is [UInt8] } == [true, false, false], "table \(index)")
            #expect(stored.map { $0.value is [UInt32] } == [false, true, false], "table \(index)")
            #expect(stored.map { $0.value is Int } == [false, false, true], "table \(index)")
        }
    }

    /// The smallest table's bytes with `count` service keys in the pool that no record refers to.
    static func unreferencedKeys(_ count: Int) -> Patch {
        var patch = Patch(TableEncoder.encode(.onlyMacOSPaused()))
        let pool = (0 ..< count).flatMap { index -> [UInt8] in
            [TableString.Kind.serviceKey.rawValue, 4] + Array(String(format: "k%03d", index).utf8)
        }
        patch.insert(pool, into: .strings, at: patch.section(.strings).offset, added: pool.count)
        return patch
    }

    @Test func `nothing is reserved for the pool before its strings are counted against the records`() {
        // A thousand strings where macOS alone, the one actor, could refer to two at most (policy-engine §8.4, step 4).
        let patch = Self.unreferencedKeys(1000)
        #expect(patch.refusal == .notReferenced(.strings))
        var decoding = TableDecoding(
            reader: ByteReader(patch.bytes),
            places: TableSection.allCases.map {
                TableDecoding.Place(offset: patch.section($0).offset, count: patch.section($0).count)
            },
            header: TableFixture.table.header
        )
        var refusal: TableRefusal?
        do {
            _ = try decoding.table()
        } catch {
            refusal = error
        }
        #expect(refusal == .notReferenced(.strings))
        // What the refused call changed before it threw is kept: no room was reserved for a string or an actor.
        #expect(decoding.pool == TablePool() && decoding.pool.run.capacity == 0)
        #expect(decoding.actors.capacity == 0)
    }

    /// Known services whose keys fill the pool to `bytes` exactly: keys of 64 bytes, and one shorter key for the
    /// rest. The policy holds no string of its own.
    static func filling(_ bytes: Int) throws -> (Policy, DestinationHistory) {
        var policy = CompileCase.policy()
        policy.paused.allAgents = true
        let whole = bytes / 66
        var keys = (0 ..< whole).map { String(format: "k%063d", $0) }
        let rest = bytes - whole * 66
        if rest > 0 {
            keys.append(String(repeating: "z", count: rest - 2))
        }
        let known = try Set(keys.map { try KnownDestination.service(ServiceKey($0)) })
        return (policy, DestinationHistory(byActor: [:], onThisMac: known, usualUpload: [:]))
    }

    @Test func `a pool of exactly 1 MiB is read, and one byte more does not fit`() throws {
        let (policy, history) = try Self.filling(TableSection.strings.maximumCount)
        let table = try TableHistoryTests.compiler.compile(policy, history: history)
        #expect(!table.header.knownShed)
        #expect(table.count(.strings) == TableSection.strings.maximumCount)
        let bytes = TableEncoder.encode(table)
        #expect(try TableDecoder.decode(bytes) == table)
        // The compiler leaves out a known service rather than pass the cap.
        let (_, more) = try Self.filling(TableSection.strings.maximumCount + 1)
        let shed = try TableHistoryTests.compiler.compile(policy, history: more)
        #expect(shed.header.knownShed && shed.header.allAgentsPaused)
        #expect(shed.count(.strings) <= TableSection.strings.maximumCount)
        // A pool one byte past the cap, written by hand, is refused by the directory before it is read.
        var patch = Patch(bytes)
        let first = patch.section(.strings).offset
        patch.set8(first + 1, patch.u8(first + 1) + 1)
        patch.insert([UInt8(ascii: "z")], into: .strings, at: first + 2, added: 1)
        #expect(patch.section(.strings).count == TableSection.strings.maximumCount + 1)
        #expect(patch.refusal == .tooManyRecords(.strings))
    }
}

/// Counts the arrays a value holds at any depth that have storage of their own: one heap block each. An array of
/// plain values holds nothing more; the elements of any other array are walked as well.
enum HeapArrays {
    static func count(in value: Any) -> Int {
        var seen: Set<UnsafeRawPointer> = []
        visit(value, &seen)
        return seen.count
    }

    private static func visit(_ value: Any, _ seen: inout Set<UnsafeRawPointer>) {
        if let array = value as? any HeapArray {
            if let address = array.storageAddress {
                seen.insert(address)
            }
            guard !array.holdsPlainValues else { return }
        }
        for child in Mirror(reflecting: value).children {
            visit(child.value, &seen)
        }
    }
}

/// An array seen through `Any`: where its storage is, if it has any, and whether its elements are plain values.
private protocol HeapArray {
    var storageAddress: UnsafeRawPointer? { get }
    var holdsPlainValues: Bool { get }
}

extension Array: HeapArray {
    fileprivate var storageAddress: UnsafeRawPointer? {
        isEmpty ? nil : withUnsafeBytes { $0.baseAddress }
    }

    fileprivate var holdsPlainValues: Bool {
        _isPOD(Element.self)
    }
}
