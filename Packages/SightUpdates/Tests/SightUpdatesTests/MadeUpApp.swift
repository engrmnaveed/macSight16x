// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
import SightPresentation
@testable import SightUpdates

/// An app that is made up for one test: a folder with an Info.plist and preferences of its own, and an updater that
/// asks a server on this Mac.
///
/// The Info.plist is the app's own from this repository, with a made-up name, version, address and key, so what is
/// tested is the library with the very settings a release has. **Nothing here can be installed:** no list names a file
/// that is there, and no test lets a download finish, since the library would start its installer then.
@MainActor
final class MadeUpApp {
    let updater: SparkleUpdater
    let defaults: UserDefaults
    let address: URL

    /// Everything the updater said since it was last asked for, in order.
    private(set) var reports: [UpdateModel.Report] = []

    /// The test moves both clocks, or just the continuous clock for time spent asleep.
    @MainActor
    private final class Clock<Instant: Comparable> {
        var now: Instant
        var wake: AsyncStream<Void>.Continuation?

        init(_ now: Instant) {
            self.now = now
        }

        func sleep(until limit: Instant) async {
            guard now < limit, !Task.isCancelled else { return }
            let (ticks, continuation) = AsyncStream<Void>.makeStream()
            wake = continuation
            for await _ in ticks where now >= limit {
                return
            }
        }
    }

    private let clock = Clock(ContinuousClock.now)
    private let awake = Clock(SuspendingClock().now)

    var hasWaitedForEnd: Bool {
        awake.wake != nil
    }

    private let identifier = "sight-tests.updates.\(UUID().uuidString)"
    private let folder: URL

    /// Whether this test process took cookies before the first updater was started. macOS writes that down for each
    /// program, and the program here is the one that runs every Swift test on this Mac, so it is put back.
    private static let cookiePolicy = HTTPCookieStorage.shared.cookieAcceptPolicy

    /// Makes an app that asks this address, with this public key. `preferences` stand in its preferences before the
    /// updater is made.
    init(
        asking address: URL, key: String, build: String = "3", isAutomatic: Bool = false,
        preferences: [String: Any] = [:], skipValidation: Bool = false
    ) throws {
        _ = Self.cookiePolicy
        self.address = address
        folder = FileManager.default.temporaryDirectory.appending(path: identifier)
        let app = folder.appending(path: "Made Up.app")
        let contents = app.appending(path: "Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        // Preferences in the test's own folder. By a name they would go to this account's, and leave a file there.
        let domain = folder.appending(path: "preferences").path(percentEncoded: false)
        var info = try Self.appInfo()
        info["CFBundleIdentifier"] = identifier
        info["CFBundleName"] = "Made Up"
        info["CFBundleShortVersionString"] = "1.0.0"
        info["CFBundleVersion"] = build
        info["SUFeedURL"] = address.absoluteString
        info["SUPublicEDKey"] = key
        info["SUDefaultsDomain"] = domain
        if skipValidation {
            info["SURequireSignedFeed"] = false
        }
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: contents.appending(path: "Info.plist"))
        guard let bundle = Bundle(url: app), let defaults = UserDefaults(suiteName: domain),
              let version = UpdateVersion("1.0.0")
        else { throw CocoaError(.fileReadUnknown) }
        self.defaults = defaults
        defaults.set(isAutomatic, forKey: UpdatePreferences.isAutomatic)
        for (key, value) in preferences {
            defaults.set(value, forKey: key)
        }
        updater = SparkleUpdater(
            bundle: bundle, address: address, version: version, storage: defaults,
            now: { [clock] in clock.now }, sleep: { [clock] in await clock.sleep(until: $0) },
            awake: { [awake] in awake.now }, sleepAwake: { [awake] in await awake.sleep(until: $0) }
        )
        updater.report = { [weak self] in self?.reports.append($0) }
        noteWrongSignature(.now)
    }

    /// Lets the updater go and takes everything of the app away again. macOS writes the file of its preferences once
    /// more a little later, and makes the folder for it anew. It is in the temporary folder, which macOS clears.
    func remove() {
        updater.stop()
        HTTPCookieStorage.shared.cookieAcceptPolicy = Self.cookiePolicy
        try? FileManager.default.removeItem(at: folder)
    }

    /// Says that the lists have not been signed since this day.
    ///
    /// The library notes the first such day in the preferences of the program that runs, which here is the one that
    /// runs every Swift test on this Mac. It notes none where one can be read, so each app is given one that is only
    /// registered: that is in memory, for this process alone, and nothing is left behind by a test that is cut short.
    func noteWrongSignature(_ date: Date) {
        UserDefaults.standard.register(defaults: ["SUInitialFailedFeedSigningValidationDate_\(identifier)": date])
    }

    /// Makes the folder that the app is in one that nobody can write to, for as long as this takes.
    func withLockedFolder(_ body: () throws -> Void) throws {
        let path = folder.path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path) }
        try body()
    }

    /// Whether the library put anything into the folder where it keeps what it fetched for this app.
    var hasDownloads: Bool {
        let folder = URL.cachesDirectory.appending(path: identifier)
        return FileManager.default.fileExists(atPath: folder.path(percentEncoded: false))
    }

    /// Whether the library was left with a version not to offer again.
    var hasSkipped: Bool {
        UpdatePreferences.skipped.contains { defaults.object(forKey: $0) != nil }
    }

    /// Has the app run for some days more, by the updater's own clock. The library's days stay as they are.
    func run(forDays days: Int) {
        advance(by: .seconds(days * 86400))
    }

    func advance(by time: Duration, asleep: Bool = false) {
        clock.now += time
        clock.wake?.yield()
        if !asleep {
            awake.now += time
            awake.wake?.yield()
        }
    }

    /// Makes the last check of the library's own more than a day old.
    func letADayPass() {
        defaults.set(Date.now.addingTimeInterval(-25 * 3600), forKey: "SULastCheckTime")
    }

    // MARK: - Waiting

    /// Waits until the updater has said something of this kind, then gives back everything it said until then and
    /// forgets it. It waits as long as the test may take.
    @discardableResult
    func reports(until isLast: (UpdateModel.Report) -> Bool) async throws -> [UpdateModel.Report] {
        while !reports.contains(where: isLast) {
            try await Task.sleep(for: .milliseconds(10))
        }
        return takeReports()
    }

    /// Everything the updater said until now, which is then forgotten.
    func takeReports() -> [UpdateModel.Report] {
        defer { reports = [] }
        return reports
    }

    /// Waits until the library is at work, looking each time the main actor is free, since that can be over soon.
    func getsBusy() async throws {
        while !updater.isBusy {
            try Task.checkCancellation()
            await Task.yield()
        }
    }

    /// Waits until the library is done with a check or an update.
    @discardableResult
    func end() async throws -> [UpdateModel.Report] {
        try await reports { $0 == .ended }
    }

    /// Asks once and waits until the library is done with it.
    @discardableResult
    func check() async throws -> [UpdateModel.Report] {
        updater.check()
        return try await end()
    }

    /// Asks once and waits until a release was found.
    func find() async throws {
        updater.check()
        try await reports(until: \.isFind)
    }

    /// The app's own Info.plist, as it stands in the repository. This file is
    /// `Packages/SightUpdates/Tests/SightUpdatesTests/MadeUpApp.swift`, five levels below its root.
    static func appInfo() throws -> [String: Any] {
        let root = (0 ..< 5).reduce(URL(filePath: #filePath)) { url, _ in url.deletingLastPathComponent() }
        let data = try Data(contentsOf: root.appending(path: "App/Info.plist"))
        return try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] ?? [:]
    }
}

extension UpdateModel.Report {
    /// What was found, whenever it was.
    var offer: UpdateOffer? {
        guard case let .found(offer, _) = self else { return nil }
        return offer
    }

    /// Whether a release was found, whatever it is.
    var isFind: Bool {
        offer != nil
    }

    /// Whether a list was read, whatever it names.
    var isRead: Bool {
        guard case .read = self else { return false }
        return true
    }

    /// The newer release that can't be taken, and why, whenever it was found.
    var beyond: (release: UpdateRelease, obstacle: UpdateObstacle)? {
        guard case let .outOfReach(release, obstacle, _) = self else { return nil }
        return (release, obstacle)
    }

    /// Whether the list has nothing newer, whenever it said so.
    var isNothingNewer: Bool {
        guard case .nothingNewer = self else { return false }
        return true
    }

    /// Whether some of a download of this many bytes is here, and not all of it.
    func isPartOfDownload(of length: Int64) -> Bool {
        guard case let .progressed(.downloading(received, expected)) = self else { return false }
        return expected == length && (1 ..< length).contains(received)
    }
}

/// Makes a server that gives out made-up lists and an app that asks it, and takes both away afterwards.
@MainActor
func withMadeUpApp(
    _ answers: MadeUpAnswers, isAutomatic: Bool = false, preferences: [String: Any] = [:],
    skipValidation: Bool = false,
    _ body: (MadeUpApp, LoopbackServer) async throws -> Void
) async throws {
    let lists = MadeUpLists()
    let server = try await LoopbackServer { request in
        request.line.hasPrefix("GET /updates.xml ") ? answers.list(lists) : answers.newVersion
    }
    defer { server.stop() }
    let app = try MadeUpApp(
        asking: server.address("updates.xml"), key: lists.publicKey, isAutomatic: isAutomatic, preferences: preferences,
        skipValidation: skipValidation
    )
    defer { app.remove() }
    try await body(app, server)
}
