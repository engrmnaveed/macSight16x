// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// Who may make and start the updater: one place each, so that no part of the app can ask for updates around the
/// model, which starts it only once the person was told (docs/engineering/views.md §19.1). The code is read as text,
/// so this finds what is written plainly, and not what somebody hides.
struct UpdateStartTests {
    // Reads: App

    /// Every Swift file that can name an updater: this package's, the model's and the app's. No other module may import
    /// the library or this package (`Scripts/check-imports.swift`).
    private static func sources() throws -> [(name: String, text: String)] {
        let root = (0 ..< 5).reduce(URL(filePath: #filePath)) { url, _ in url.deletingLastPathComponent() }
        var found: [(String, String)] = []
        for folder in ["App", "Packages/SightUpdates/Sources", "Packages/SightPresentation/Sources"] {
            let files = FileManager.default.enumerator(
                at: root.appending(path: folder), includingPropertiesForKeys: nil
            )
            while let file = files?.nextObject() as? URL {
                guard file.pathExtension == "swift" else { continue }
                try found.append((file.lastPathComponent, String(contentsOf: file, encoding: .utf8)))
            }
        }
        return found
    }

    @Test func `one file makes the library's updater, and one other the only word to start it`() throws {
        let sources = try Self.sources()
        // The folders are there and were read.
        #expect(sources.contains { $0.name == "SparkleUpdater.swift" })
        #expect(sources.contains { $0.name == "AppDelegate.swift" })
        func files(with text: String) -> [String] {
            sources.filter { $0.text.contains(text) }.map(\.name).sorted()
        }
        #expect(files(with: "SPUUpdater(") == ["SparkleUpdater.swift"])
        #expect(files(with: "case .start: service?.start()") == ["AppUpdates.swift"])
        // The library's ready-made controllers start an updater when they are made.
        for other in ["SPUStandardUpdaterController", "SPUStandardUserDriver", "SUUpdater"] {
            #expect(files(with: other).isEmpty)
        }
        // The app has one line that makes the updater, and that line gives it to `AppUpdates` and to nothing else.
        let app = try #require(sources.first { $0.name == "AppUpdates+App.swift" })
        #expect(files(with: "SparkleUpdater(") == [app.name])
        #expect(files(with: "import SightUpdates") == [app.name])
        #expect(app.text.components(separatedBy: "SparkleUpdater").count == 2)
        #expect(app.text.contains("            makeService: { SparkleUpdater(storage: UserDefaults.standard) }\n"))
    }

    /// Only a quit or an uninstall can stop updates. Look for the event itself, even through a local name, and
    /// for closing the conversation or dropping the updater without asking the service to stop.
    /// If Sight keeps checking after `stop()` leaves a transfer running, answers can add up in memory and 1.0
    /// needs a size limit.
    @Test func `only the stop step calls stop and only quitting or removing Sight asks for it`() throws {
        let stop = /\bstopUpdates\b|\bstop\s*(?:\(\s*\)|$)|\.\s*stop(?:ped)?\b/
            .wordBoundaryKind(.simple)
        let drop = /\bdisconnect\b|\bupdater\s*=\s*nil\b|\bconversation\s*\??\s*\.\s*close\b/
            .wordBoundaryKind(.simple)
        let lines = try Self.sources().flatMap { file in
            file.text.split(separator: "\n").compactMap { line -> String? in
                let code = line.trimmingCharacters(in: .whitespaces).replacing("`", with: "")
                guard !code.hasPrefix("//"), code.contains(stop) || code.contains(drop) else { return nil }
                return "\(file.name): \(code)"
            }
        }
        #expect(lines.sorted() == (Self.updates + Self.others).sorted())
    }

    /// Include the unrelated calls as well, so no spelling of the receiver gets a free pass.
    private static let others = [
        "ActorsReads.swift: soon.stop()", "ActorsReads.swift: soon.stop()", "ActorsReads.swift: soon.stop()",
        "AgentsFeed.swift: stop()", "AgentsFeed.swift: stop()", "AgentsFeed.swift: stop()",
        "AgentsFeed.swift: func stop() {", "AgentsFeed.swift: source?.soon.stop()",
        "AgentsFeed.swift: source.soon.stop()", "AgentsFeed.swift: source.soon.stop()",
        "AppDelegate.swift: feed?.stop()", "AppDelegate.swift: await wiring.stop(within: Self.stopLimit)",
        "AppDelegate.swift: async let recordingEnd: Void? = pages?.stop()",
        "DaySoonAgain.swift: func stop() {", "HoldPromptController.swift: turns.stop()",
        "HoldPromptTurns.swift: func stop() {", "MeterFeed.swift: public func stop() {",
        "NowFeeds.swift: func stop() {",
        "RecordingPages.swift: func stop() async {", "RecordingPages.swift: recent.stop()",
        "RecordingPages.swift: _ = await owner.stop(.quit)",
        "RealParts.swift: switch await pipeline.stop(rebuilding: rebuilding) {",
        "RealParts.swift: await sessions.service.stop()",
        "UninstallRun.swift: && store.state.withLock { $0.pending == nil && !$0.stopped }",
        "UninstallRun.swift: guard case .ended = await live.stop(why, by: end) else { return .notStopped }",
        "UninstallRun.swift: return keeping && store?.state.withLock(\\.keptClear) != true "
            + "? .stoppedStillOwing : .stopped",
        "HoldNotice+Late.swift: case .timedOut(.stop), .noApp(.stop), .noRoom(.stop): stopped(answered)",
        "ActivityLine+Sentence.swift: case .stopped: self = .stopped",
        "ActivityTableRow+Burst.swift: case .stopped: .stopped",
        "NetworkRow+Destination.swift: case .stopped: self = .stopped",
        "NetworkPage+Day.swift: stopped: day?.stopped?.text,",
        "LookBudget.swift: $0.stopped = true",
        "RealParts.swift: store.state.withLock { $0.stopped = true }",
        "LiveLists.swift: guard !state.stopped else { return false }",
        "LiveLists.swift: store.state.withLock { !$0.stopped && store.flows.hold === reading.turn }",
        "LiveLists.swift: guard !$0.stopped, $0.pending == nil, store.flows.hold === reading.turn else { return }",
        "LiveLists.swift: store.state.withLock { !$0.stopped && store.flows.givesFarEnds }",
        "LiveLists.swift: store.state.withLock { !$0.stopped && store.flows.hold === turn }",
        "LiveReport.swift: if !$0.stopped, lists.store.flows.hold === lists.turn {",
        "Uninstaller.swift: case let .stopped(reason):",
        "Uninstaller.swift: return .stopped(reason)",
        "Uninstaller.swift: return .stopped(reason)",
        "Uninstaller.swift: guard updateHasStopped else { return .stopped(.updateUnderWay) }",
        "Uninstaller.swift: case .stillOn: .stopped(.loginItemStillOn)",
        "Uninstaller.swift: case .unknown: return .stopped(Self.reasonNotOpen(parts))",
        "Uninstaller.swift: return isFinished ? nil : .stopped(.earlierDeletionUnfinished)",
    ]

    private static let updates = [
        "AppDelegate.swift: async let updatesEnd = updatesHandle.updates?.stopUpdates(within: Self.stopLimit)",
        "Uninstaller.swift: let updateHasStopped = await parts.stopUpdates(within: Self.updateLimit)",
        "UninstallParts.swift: func stopUpdates(within limit: Duration) async -> Bool",
        "UninstallRun.swift: func stopUpdates(within limit: Duration) async -> Bool {",
        "UninstallRun.swift: guard await actions.updates.stopUpdates(within: limit), "
            + "!Task.isCancelled else { return false }",
        "UninstallServices.swift: func stopUpdates(within limit: Duration) async -> Bool {",
        "UninstallServices.swift: await updates?.stopUpdates(within: limit) ?? true",
        "AppUpdates.swift: public func stopUpdates(within limit: Duration) async -> Bool {",
        "AppUpdates.swift: handle(.stopped)",
        "AppUpdates.swift: case .stop: service?.stop()",
        "UpdateModel.swift: case .stopped:",
        "UpdateModel.swift: case .launched, .told, .turned, .chosen, .stopped, .resumed, .updater:",
        "UpdateModel.swift: return [.stop]",
        "UpdateModel+Events.swift: case stop",
        "UpdaterService.swift: func stop()",
        "SparkleUpdater.swift: public func stop() {",
        "SparkleUpdater.swift: private func disconnect() {",
        "SparkleUpdater.swift: disconnect()",
        "SparkleUpdater.swift: disconnect()",
        "SparkleUpdater.swift: disconnect()",
        "SparkleUpdater.swift: conversation?.close()",
        "SparkleUpdater.swift: updater = nil",
    ]
}
