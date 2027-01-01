// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightExplain
import SightPresentation
import SightStore
import Synchronization
import Testing

@Suite(.timeLimit(.minutes(5)))
struct RecordingDamagedMarkTests {
    private static let marks = [
        "path_truncated", "signing_id_truncated", "team_id_truncated", "platform", "ad_hoc", "validity", "signing_none",
        "key_kind", "key_truncated", "program.key_kind", "program.key_truncated", "two",
    ]
    private static let text = "'damaged-mark'"
    private static let bytes = "x'62726f6b656e2d6d61726b'"

    /// Let SQLite write the wrong type on a closed copy, as in DamagedMarkTests. The definitions
    /// have their original text again when the record goes back to the running store.
    private func damage(_ rig: RecordingRig, _ mark: String, _ value: String) throws {
        let copy = try RecordingRig()
        try Data().write(to: copy.file)
        try rig.copyRecord(to: copy)
        if mark.hasPrefix("program.") {
            try copy.execute("UPDATE actor SET kind = 5, key_kind = 2, key = CAST((SELECT path FROM process) AS BLOB)")
        }
        let columns = mark == "two" ? ["path_truncated", "key_kind"] : [String(mark.split(separator: ".").last ?? "")]
        func change(_ old: String, to new: String) throws {
            let handle = try FileHandle(forUpdating: copy.file)
            defer { try? handle.close() }
            var data = try #require(try handle.readToEnd())
            for column in columns {
                let range = try #require(data.range(of: Data(" \(column) \(old)".utf8)))
                data.replaceSubrange(range, with: " \(column) \(new)".utf8)
            }
            try handle.seek(toOffset: 0)
            try handle.write(contentsOf: data)
        }
        try change("INTEGER", to: "ANY    ")
        for (index, column) in columns.enumerated() {
            let table = column.hasPrefix("key_") ? "actor" : "process"
            let other = value == Self.text ? Self.bytes : Self.text
            let given = index == 0 ? value : other
            try copy.execute("PRAGMA ignore_check_constraints = ON; UPDATE \(table) SET \(column) = \(given)")
        }
        try change("ANY    ", to: "INTEGER")
        try copy.copyRecord(to: rig)
        try #require(try rig.count("SELECT count(*) FROM pragma_quick_check WHERE quick_check <> 'ok'") > 0)
    }

    @Test(.serialized, arguments: marks, [text, bytes])
    func `deleting the open record lets the pipeline record places again`(_ mark: String, value: String) async throws {
        let run = try await RecordingDeletionTests.Run()
        let (rig, owner) = (run.rig, run.owner)
        rig.reads.identity.withLock {
            $0 = SigningIdentity(
                signingIdentifier: ObservedString("com.example.reader"), teamIdentifier: ObservedString("EXAMPLETEAM"),
                isPlatformBinary: false, isAdHoc: false, validity: .anchoredToApple
            )
        }
        try await run.start()
        try await rig.record(1, by: owner, count: 1)
        let store = try #require(await owner.started.store)
        try #require(try rig.count("SELECT count(*) FROM process WHERE team_id IS NOT NULL") == 1)
        try #require(try rig.count("SELECT count(*) FROM actor WHERE key_kind = 1") == 1)
        try damage(rig, mark, value)
        let cleared = await owner.listsChanged()
        #expect(cleared == (mark == "signing_none"))
        if !cleared {
            #expect(!store.flows.givesFarEnds)
            #expect(store.flows.clearing != nil)
        }
        let deletion = await DeleteEverythingModel(eraser: run.record)
        try #require(await deletion.canAsk)
        await deletion.ask()
        await deletion.confirm()
        try await rig.wait { await deletion.stage == .idle }
        #expect(await deletion.failure == nil)
        let time = try #require(try await store.flows.lastErased())
        #expect(await run.record.standing == .open(deleted: time, leftovers: nil))
        #expect(try rig.places() == .none)
        #expect(try rig.count("SELECT count(*) FROM flow") == 0)
        #expect(try rig.count("SELECT count(*) FROM pragma_integrity_check WHERE integrity_check <> 'ok'") == 0)
        await owner.makeOwedChanges()
        try #require(store.flows.hold == nil)
        try await rig.record(2, by: owner, count: 1)
        #expect(try rig.count("SELECT count(*) FROM flow WHERE remote_address = x'CB007102'") == 1)
        #expect(store.flows.givesFarEnds)
        _ = await owner.stop(.quit)
    }

    @Test func `a record that fails the check on opening stays out of reach of deletion`() async throws {
        let rig = try RecordingRig()
        let old = try await rig.running()
        try await rig.record(1, by: old, count: 1)
        _ = await old.stop(.quit)
        try damage(rig, "two", Self.text)
        let formatter = SightFormatter(
            locale: Locale(identifier: "en_US"), calendar: Calendar(identifier: .gregorian), timeZone: .gmt
        )
        for _ in 1 ... 2 {
            let run = try await RecordingDeletionTests.Run { parts in
                parts.location = { rig.file }
            }
            await run.owner.start()
            #expect(await run.owner.standing == .storeNotOpen)
            try await run.rig.wait { run.rig.last?.standing == .storeNotOpen }
            #expect(run.rig.last?.failure == .failedIntegrityCheck)
            #expect(run.rig.last?.days == nil)
            let deletion = await DeleteEverythingModel(eraser: run.record)
            await deletion.refresh()
            #expect(await run.record.standing == .notOpen)
            #expect(await !deletion.canAsk)
            let line = await deletion.line(now: run.rig.time.wallTime(), formatter: formatter)
            #expect(line == "Sight couldn't open its record, so nothing can be deleted from here. Quit Sight and "
                + "open it again.")
            #expect(await run.record.erase() == .other)
            #expect(try rig.places().flows == 1)
            _ = await run.owner.stop(.quit)
        }
    }
}
