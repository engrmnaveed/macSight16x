// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import Testing

/// A Library and preferences that belong only to this test.
struct UninstallFilesTests {
    private let files = FileManager.default
    private let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private let name = SightProduct.appBundleIdentifier

    private var parts: UninstallFiles {
        UninstallFiles(library: root)
    }

    private func place(_ item: UninstallLeftover) -> URL {
        root.appending(path: item.pathInLibrary)
    }

    private func put(_ file: URL) throws {
        try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([7]).write(to: file)
    }

    private func link(_ file: URL, to target: URL) throws {
        try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try files.createSymbolicLink(at: file, withDestinationURL: target)
    }

    private func exists(_ file: URL) -> Bool {
        files.fileExists(atPath: file.path)
    }

    @Test func `only the four named places go including every updater download`() async throws {
        defer { try? files.removeItem(at: root) }
        let caches: [UninstallLeftover] = [.caches, .webStorage, .cookies, .windowState]
        #expect(Set(caches + [.settings]) == Set(UninstallLeftover.allCases))
        for item in caches {
            let folder = place(item)
            try put(item == .cookies ? folder : folder.appending(path: "org.sparkle-project.Sparkle/.download"))
            try put(folder.appendingPathExtension("other"))
        }
        try put(place(.settings))
        let record = root.appending(path: "Application Support/\(name)/Sight.sqlite")
        try put(record)
        #expect(await parts.deleteCaches() == [])
        for item in caches {
            #expect(!exists(place(item)))
            #expect(exists(place(item).appendingPathExtension("other")))
        }
        #expect(exists(place(.settings)))
        #expect(exists(record))
        #expect(await parts.deleteCaches() == [])
    }

    private final class Recreate: NSObject, FileManagerDelegate {
        let first: URL
        let next: URL

        init(first: URL, next: URL) {
            self.first = first
            self.next = next
        }

        func fileManager(_: FileManager, shouldRemoveItemAtPath path: String) -> Bool {
            if path == next.path {
                do {
                    try Data([8]).write(to: first)
                } catch {
                    Issue.record(error)
                }
            }
            return true
        }
    }

    @Test func `a cache that comes back during the next removal is named as left`() async throws {
        defer { try? files.removeItem(at: root) }
        let delegate = Recreate(first: place(.caches), next: place(.webStorage))
        try put(delegate.first)
        try put(delegate.next)
        let manager = FileManager()
        manager.delegate = delegate
        #expect(await parts.deleteCaches(using: manager) == [.caches])
        #expect(exists(delegate.first))
        #expect(!exists(delegate.next))
    }

    @Test(arguments: [UninstallLeftover.caches, .webStorage, .windowState, .cookies])
    func `a link in place of a cache goes alone`(item: UninstallLeftover) async throws {
        try await checkLinks(item, nested: false)
    }

    @Test func `links within a cache leave everything beside and behind it alone`() async throws {
        try await checkLinks(.caches, nested: true)
    }

    private func checkLinks(_ item: UninstallLeftover, nested: Bool) async throws {
        defer { try? files.removeItem(at: root) }
        let target = root.appending(path: "outside")
        let behind = target.appending(path: "mine")
        let beside = place(item).deletingLastPathComponent().appending(path: "mine")
        try put(behind)
        try put(beside)
        if nested {
            try link(place(item).appending(path: "inside/nested"), to: target)
            try link(place(item).appending(path: "another"), to: behind)
            try link(place(item).appending(path: "broken"), to: root.appending(path: "absent"))
        } else {
            try link(place(item), to: target)
        }
        #expect(await parts.deleteCaches() == [])
        #expect(!exists(place(item)))
        for url in [behind, beside] {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            #expect(try handle.readToEnd() == Data([7]))
        }
    }

    @Test func `a link above Sight's places stays and reports just the affected places`() async throws {
        defer { try? files.removeItem(at: root) }
        let target = root.appending(path: "outside")
        let behind = target.appending(path: name)
        try put(behind)
        try link(place(.webStorage).deletingLastPathComponent(), to: target)
        try put(place(.caches).appending(path: "one"))
        #expect(await parts.deleteCaches() == [.webStorage, .cookies])
        #expect(!exists(place(.caches)))
        #expect(exists(place(.webStorage)))
        #expect(exists(behind))
    }

    @Test func `a dangling link goes too and an unexpected directory at a file stays`() async throws {
        defer { try? files.removeItem(at: root) }
        try link(place(.caches), to: root.appending(path: "absent"))
        let other = place(.cookies).appending(path: "mine")
        try put(other)
        #expect(await parts.deleteCaches() == [.cookies])
        #expect(try files.contentsOfDirectory(atPath: root.appending(path: "Caches").path).isEmpty)
        #expect(exists(other))
    }

    @MainActor
    @Test(arguments: [1, 2])
    func `both synchronizations must succeed before deleting the plist`(failure: Int) throws {
        defer { try? files.removeItem(at: root) }
        try put(place(.settings))
        var calls: [String] = []
        let removed = parts.deleteSettings(
            synchronize: { domain in
                #expect(domain == name)
                calls.append("flush")
                return calls.count(where: { $0 == "flush" }) != failure
            },
            removeDomain: { _ in calls.append("remove") }, isEmpty: { _ in true }
        )
        #expect(!removed)
        #expect(calls == (failure == 1 ? ["flush"] : ["flush", "remove", "flush"]))
        #expect(exists(place(.settings)))
    }

    @MainActor
    @Test func `the app domain with every updater key and its file alone go`() throws {
        defer { try? files.removeItem(at: root) }
        let other = place(.settings).appendingPathExtension("other")
        try put(other)
        try put(place(.settings))
        try put(place(.cookies))
        let others = ["NSGlobalDomain": ["key"], name + ".other": ["key"]]
        var domains = others
        domains[name] = ["SUEnableAutomaticChecks", "other", "SUSkippedVersion"]
        let removed = parts.deleteSettings(
            synchronize: { _ in true }, removeDomain: { domains[$0] = nil },
            isEmpty: { domains[$0] == nil }
        )
        #expect(removed)
        #expect(domains == others)
        #expect(!exists(place(.settings)))
        #expect(exists(place(.cookies)))
        #expect(exists(other))
        #expect(parts.deleteSettings(synchronize: { _ in true }, removeDomain: { _ in }, isEmpty: { _ in true }))
    }

    @MainActor
    @Test func `neither an empty domain nor an absent file suffices alone`() throws {
        defer { try? files.removeItem(at: root) }
        try put(place(.settings))
        #expect(!parts.deleteSettings(synchronize: { _ in true }, removeDomain: { _ in }, isEmpty: { _ in false }))
        #expect(!exists(place(.settings)))
        let recreated = parts.deleteSettings(synchronize: { _ in true }, removeDomain: { _ in }, isEmpty: { _ in
            try? put(place(.settings))
            return true
        })
        #expect(exists(place(.settings)))
        #expect(!recreated)
        try files.removeItem(at: place(.settings))
        let stranger = place(.settings).appending(path: "keep")
        try put(stranger)
        #expect(!parts.deleteSettings(synchronize: { _ in true }, removeDomain: { _ in }, isEmpty: { _ in true }))
        #expect(exists(stranger))
    }

    @MainActor
    @Test func `a settings link goes before the service acts and its target stays`() throws {
        defer { try? files.removeItem(at: root) }
        let target = root.appending(path: "other")
        try put(target)
        try link(place(.settings), to: target)
        var asked: [String] = []
        let removed = parts.deleteSettings(
            synchronize: { _ in !exists(place(.settings)) },
            removeDomain: {
                #expect(!exists(place(.settings)))
                asked.append($0)
            },
            isEmpty: { $0 == name }
        )
        #expect(removed)
        #expect(asked == [name])
        #expect(exists(target))
        #expect(!exists(place(.settings)))
    }
}
