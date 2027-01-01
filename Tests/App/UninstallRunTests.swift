// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightExplain
import SightPresentation
import SightStore
import Synchronization
import Testing

@MainActor
@Suite(.timeLimit(.minutes(5)))
struct UninstallRunTests {
    actor Login: LoginItemService {
        var isOn = true
        var pause: RecordingWait?

        func read() -> LoginItemReading {
            LoginItemReading(status: isOn ? .opensAtLogin : .off, isInPlaceThatLasts: true)
        }

        func hold(_ wait: RecordingWait) {
            pause = wait
        }

        func turnOff() async {
            isOn = false
            await pause?.wait()
        }

        func turnOn() {
            isOn = true
        }

        @MainActor func openSystemSettings() {
            Issue.record("Unexpected login settings request")
        }
    }

    @MainActor
    final class Example {
        let login = Login()
        let trash = UninstallBundleTests.Trash()
        let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        var events: [String] = []
        var pending: Task<Void, Never>?
        var updates: AppUpdates?
        var vitals: RecordingWait?
        var vitalsStopped = true
        let memory = UninstallShutdownTests.Memory()
        lazy var storage = ClosingSettings(memory)
        var writersIdle = true
        var presses: [UninstallPress] = []
        var cache: URL {
            home.appending(path: UninstallLeftover.caches.pathInLibrary)
        }

        func make(_ owner: LiveWiring<RealParts>) async throws -> UninstallRun {
            let url = home.appending(path: "Copy.app")
            let contents = url.appending(path: "Contents")
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
            let data = try PropertyListSerialization.data(
                fromPropertyList: ["CFBundleIdentifier": SightProduct.appBundleIdentifier], format: .xml, options: 0
            )
            try data.write(to: contents.appending(path: "Info.plist"))
            return await UninstallRun(owner, actions: UninstallActions(
                bundle: UninstallBundle(url: url, home: home, trash: trash), files: UninstallFiles(library: home),
                login: UninstallLogin(service: login), updates: UninstallUpdates(updates: updates),
                pending: {
                    self.events.append("pending")
                    return self.pending
                },
                storage: storage,
                stopMeter: { self.events.append("meter") },
                closeWindows: {
                    self.storage.keep(.number(1), forKey: "late frame")
                    self.events.append("close")
                },
                removeItem: { self.events.append("item") },
                stopVitals: { _ in
                    self.events.append("vitals")
                    await self.vitals?.wait()
                    return self.vitalsStopped
                },
                writersIdle: { self.writersIdle },
                synchronize: { _ in
                    self.events.append("flush")
                    return true
                },
                removeDomain: { _ in
                    #expect(!FileManager.default.fileExists(atPath: self.cache.path))
                    self.events.append("settings")
                },
                isEmpty: { _ in true }, noticeAction: { self.presses.append($0) }
            ))
        }

        deinit {
            try? FileManager.default.removeItem(at: home)
        }
    }

    func answer(_ parts: UninstallRun, keep: Bool) async throws -> Uninstaller {
        let model = Uninstaller(parts: parts)
        model.ask()
        while model.state == .idle {
            try Task.checkCancellation()
            await Task.yield()
        }
        guard case .asking = model.state else { throw StoreError.cannotOpen }
        model.answer(keep ? .keepData : .deleteData)
        return model
    }

    func end(_ model: Uninstaller) async throws -> UninstallEnding {
        while true {
            if case let .ended(ending, _) = model.state {
                return ending
            }
            try Task.checkCancellation()
            await Task.yield()
        }
    }
}

extension UninstallRunTests {
    @Test(arguments: [true, false], [true, false])
    func `only the chosen record goes and the app goes last`(keep: Bool, clean: Bool) async throws {
        let rig = try RecordingRig()
        let owner = try await rig.running()
        try await rig.record(1, by: owner, count: 1)
        let example = Example()
        example.writersIdle = clean
        let parts = try await example.make(owner)
        #expect(await parts.deleteRecord() == .failed)
        let model = try await answer(parts, keep: keep)
        #expect(try await end(model) == .finished(
            app: .inTrash, record: keep ? .kept : .deleted, leftovers: clean ? [] : [.settings]
        ))
        let writes = clean ? ["flush", "settings", "flush"] : []
        #expect(example.events == ["pending", "meter", "close", "item", "vitals"] + writes)
        #expect(example.memory.calls == 0)
        #expect(parts.windows != nil)
        #expect(example.trash.calls.withLock { $0.count } == 1)
        #expect(await !example.login.isOn)
        #expect(FileManager.default.fileExists(atPath: rig.file.path) == keep)
        if keep {
            #expect(try rig.count("SELECT count(*) FROM flow") == 1)
            #expect(await parts.deleteRecord() == .failed)
        }
    }

    @Test(arguments: [true, false])
    func `a failed open is unknown and only a verified close allows deletion`(closed: Bool) async throws {
        let rig = try RecordingRig()
        let owner = rig.make { parts in
            parts.open = { _ in
                if closed {
                    throw StoreError.cannotOpen
                }
                throw LiveCloseFailure()
            }
        }
        await owner.start()
        let example = Example()
        let parts = try await example.make(owner)
        #expect(await parts.isEarlierDeletionOwed() == .unknown(.notReported))
        let stop = await parts.stopEverything(keepsRecord: false, within: .seconds(10))
        #expect(stop == (closed ? .stopped : .notStopped))
        #expect(await parts.deleteRecord() == (closed ? .deleted : .failed))
    }

    @Test func `an absent parent and a dangling data folder are probed anew`() async throws {
        let rig = try RecordingRig()
        let outer = rig.folder.appending(path: "disk")
        let folder = outer.appending(path: "data", directoryHint: .notDirectory)
        let owner = rig.make {
            $0.location = { folder.appending(path: "record.sqlite") }
            $0.open = { _ in throw StoreError.cannotOpen }
        }
        await owner.start()
        let parts = try await Example().make(owner)
        #expect(parts.isRecordWithinReach())
        try FileManager.default.moveItem(at: outer, to: rig.folder.appending(path: "away"))
        #expect(!parts.isRecordWithinReach())
        try FileManager.default.createDirectory(at: outer, withIntermediateDirectories: false)
        try FileManager.default.createSymbolicLink(at: folder, withDestinationURL: rig.folder.appending(path: "gone"))
        #expect(parts.recordLink() == .folder)
        #expect(parts.linkURL?.path == folder.path)
        #expect(parts.isAnotherCopyOpen())
        _ = await owner.stop(.quit)
    }

    @Test func `a late link names the exact companion and prevents every deletion`() async throws {
        let rig = try RecordingRig()
        let example = Example()
        let parts = try await example.make(rig.running())
        #expect(parts.recordLink() == nil)
        #expect(parts.isRecordWithinReach())
        #expect(await parts.stopEverything(keepsRecord: false, within: .seconds(10)) == .stopped)
        let leaf = URL(filePath: rig.file.path + "-journal")
        try FileManager.default.createSymbolicLink(at: leaf, withDestinationURL: example.home.appending(path: "gone"))
        #expect(parts.recordLink() == .file)
        #expect(parts.linkURL?.path == leaf.path)
        #expect(await parts.deleteRecord() == .failed)
        #expect(FileManager.default.fileExists(atPath: rig.file.path))
    }

    @Test func `a locker at the old name cannot speak for the record`() async throws {
        let rig = try RecordingRig()
        let owner = try await rig.running()
        let parts = try await Example().make(owner)
        #expect(!parts.isAnotherCopyOpen())
        #expect(await parts.stopEverything(keepsRecord: false, within: .seconds(10)) == .stopped)
        try FileManager.default.removeItem(at: OpenCopy.file(beside: rig.file))
        let new = try OpenCopy(beside: rig.file)
        #expect(new.mayRecord)
        #expect(parts.isAnotherCopyOpen())
        #expect(await parts.deleteRecord() == .failed)
        #expect(FileManager.default.fileExists(atPath: rig.file.path))
    }

    @Test(arguments: [true, false])
    func `the final answer cleanup must actually finish`(fails: Bool) async throws {
        let rig = try RecordingRig()
        let owner = try await rig.running()
        let example = Example()
        let parts = try await example.make(owner)
        #expect(await parts.isEarlierDeletionOwed() == .known(false))
        try rig.execute("INSERT INTO program_answer_debt VALUES (1)")
        #expect(await parts.isEarlierDeletionOwed() == .known(true))
        #expect(await parts.finishEarlierDeletion())
        #expect(try rig.count("SELECT count(*) FROM program_answer_debt") == 0)
        let pause = RecordingWait()
        defer { pause.release() }
        await example.login.hold(pause)
        let model = try await answer(parts, keep: true)
        try await pause.reached()
        try rig.execute("INSERT INTO program_answer_debt VALUES (1)")
        if fails {
            try rig.execute("""
            CREATE TRIGGER unpaid BEFORE DELETE ON program_answer_debt BEGIN SELECT RAISE(ABORT, 'held'); END
            """)
        }
        pause.release()
        let outcome = try await end(model)
        if fails {
            #expect(outcome == .deletionStillOwed(loginItemLeftOff: false))
            #expect(await example.login.isOn)
            #expect(example.trash.calls.withLock { $0.isEmpty })
        } else {
            #expect(outcome == .finished(app: .inTrash, record: .kept, leftovers: []))
        }
        #expect(try rig.count("SELECT count(*) FROM program_answer_debt") == (fails ? 1 : 0))
    }

    @Test func `a list still being read is applied before keeping the record`() async throws {
        let rig = try RecordingRig()
        let owner = try await rig.running()
        try await rig.record(1, by: owner, count: 1)
        let example = Example()
        let parts = try await example.make(owner)
        let pause = RecordingWait()
        defer { pause.release() }
        rig.apps.answers.withLock {
            $0.named = .app(RecordingApps.app())
            $0.wait = pause
        }
        let change = Task { await owner.checkDefaultBrowser() }
        try await pause.reached()
        #expect(await owner.changes.hold == nil)
        #expect(await owner.turnsUnderWay == 1)
        let model = try await answer(parts, keep: true)
        while example.events.isEmpty {
            try Task.checkCancellation()
            await Task.yield()
        }
        #expect(model.state == .preparing(nil))
        #expect(try rig.places().flows == 1)
        pause.release()
        await change.value
        #expect(try await end(model) == .finished(app: .inTrash, record: .kept, leftovers: []))
        #expect(try rig.count("SELECT count(*) FROM flow") == 1)
        #expect(try rig.places() == .none)
        _ = await owner.stop(.quit)
    }
}
