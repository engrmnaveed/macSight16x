// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightPresentation
@testable import SightUpdates
import Testing

extension LoopbackTests {
    @MainActor
    struct Uninstall {
        /// Stop at each exit from preparation three times. A daily answer must survive all three. A requested
        /// answer must be cancelled each time. Only the final press is answered, once, with a real signed list.
        @Test(arguments: Interruption.allCases, UninstallCheck.allCases)
        func `calling off an uninstall never leaves two answers coming in`(
            reason: Interruption, check: UninstallCheck
        ) async throws {
            let answers = MadeUpAnswers { .init(body: $0.same, waits: true) }
            let settings = check == .idle ? ["SULastCheckTime": Date.now] : [:]
            try await withMadeUpApp(answers, isAutomatic: check != .requested, preferences: settings) { app, server in
                let updates = try Start.updates(of: app, isTold: true)
                let parts = InterruptedUninstall(updates, reason)
                let removal = Uninstaller(parts: parts)
                parts.removal = removal
                let receive = app.updater.report
                var words: [UpdateModel.Report] = []
                app.updater.report = {
                    words.append($0)
                    receive($0)
                }
                updates.handle(check == .requested ? .pressedCheckNow : .launched)
                if check != .idle {
                    try await Time.wait { server.pieces == 1 }
                }
                for attempt in 1 ... 3 {
                    let before = try #require(app.updater.conversation)
                    try await parts.interrupt(removal, attempt: attempt)
                    #expect((app.updater.conversation === before) == (check == .daily))
                    #expect(updates.model.session == (check == .daily ? .checking : .none))
                    if check == .idle, attempt < 3 {
                        #expect(server.connections == 0)
                        continue
                    }
                    updates.pressSettingsRow()
                    let cancelled = check == .requested ? attempt : 0
                    try await Time.wait { server.pieces > cancelled && server.hangups >= cancelled }
                    #expect(server.connections == cancelled + 1 && server.hangups == cancelled)
                    #expect(updates.model.session == .checking && updates.model.answer == nil)
                }
                #expect(words == (check == .daily ? Array(repeating: .began, count: 4) : []))
                server.finishAnswer()
                try await Time.wait { words.contains(.ended) }
                #expect(words.filter(\.isRead).count == 1 && words.filter(\.isNothingNewer).count == 1)
                #expect(words.count == (check == .daily ? 7 : 3))
                #expect(updates.model.answer?.newest.build == 3 && updates.model.fault == nil)
                #expect(server.connections == (check == .requested ? 4 : 1))
            }
        }

        /// The daily answer comes before the uninstall is called off. It cannot write back the deleted settings.
        @Test func `an answer while stopped is left alone and the next press asks afresh`() async throws {
            let answers = MadeUpAnswers { .init(body: $0.newer, waits: true) }
            try await withMadeUpApp(answers, isAutomatic: true) { app, server in
                app.updater.start()
                try await Time.wait { server.pieces == 1 }
                let held = try #require(app.updater.conversation)
                app.updater.stop()
                let keys = ["SUScheduledCheckInterval", "SUSendProfileInfo", "SUAutomaticallyUpdate"]
                for key in keys {
                    app.defaults.removeObject(forKey: key)
                }
                app.updater.check()
                server.finishAnswer()
                try await Time.wait { held.check == nil }
                #expect(app.takeReports() == [.began])
                #expect(!app.hasDownloads && !app.hasSkipped)
                for key in keys {
                    #expect(app.defaults.object(forKey: key) == nil)
                }
                app.updater.start()
                #expect(app.updater.conversation !== held)
                app.updater.check()
                try await Time.wait { server.pieces == 2 }
                server.finishAnswer()
                try await Time.wait { app.reports.contains(where: \.isFind) }
                #expect(server.connections == 2)
            }
        }
    }
}

enum UninstallCheck: CaseIterable {
    case idle, daily, requested
}

enum Interruption: CaseIterable {
    case cancelled, unfinished, unknown, anotherCopy, login

    var ending: UninstallEnding? {
        switch self {
        case .cancelled: nil
        case .unfinished: .earlierDeletionUnfinished
        case .unknown: .recordNotOpen
        case .anotherCopy: .anotherCopyOpen
        case .login: .loginItemStillOn
        }
    }
}

/// Only updates run for real. The uninstaller must turn back before it can stop Sight or delete anything.
@MainActor
private final class InterruptedUninstall: UninstallParts {
    private let updates: AppUpdates
    private let reason: Interruption
    private var resumes = 0
    weak var removal: Uninstaller?

    init(_ updates: AppUpdates, _ reason: Interruption) {
        self.updates = updates
        self.reason = reason
    }

    func interrupt(_ removal: Uninstaller, attempt: Int) async throws {
        removal.ask()
        try await LoopbackTests.Time.wait { removal.state != .idle }
        guard case .asking = removal.state else {
            Issue.record("Uninstall did not begin")
            return
        }
        removal.answer(reason == .unfinished || reason == .unknown ? .keepData : .deleteData)
        try await LoopbackTests.Time.wait { self.resumes == attempt }
        if let expected = reason.ending {
            guard case let .ended(actual, _) = removal.state else {
                Issue.record("Missing uninstall notice")
                return
            }
            #expect(actual == expected)
            removal.closeNotice()
        }
        #expect(removal.state == .idle && !updates.model.isStopped)
    }

    func app() async -> UninstallApp {
        .moves
    }

    func updateStage() -> UninstallUpdateStage {
        updates.uninstallStage
    }

    func isAnotherCopyOpen() -> Bool {
        reason == .anotherCopy && updates.model.isStopped
    }

    func recordLink() -> UninstallRecordLink? {
        nil
    }

    func isRecordWithinReach() -> Bool {
        true
    }

    func isEarlierDeletionOwed() async -> Observed<Bool> {
        reason == .unknown ? .unknown(.notReported) : .known(true)
    }

    func finishEarlierDeletion() async -> Bool {
        false
    }

    func turnOffLoginItem() async -> UninstallLoginItem {
        .stillOn
    }

    func stopUpdates(within limit: Duration) async -> Bool {
        let stopped = await updates.stopUpdates(within: limit)
        #expect(stopped && updates.model.isStopped)
        if reason == .cancelled {
            removal?.cancel()
        }
        return stopped
    }

    func resumeUpdates() {
        updates.resumeUpdates()
        resumes += 1
    }

    func stopEverything(keepsRecord _: Bool, within _: Duration) async -> UninstallStop {
        Issue.record("Uninstall went past preparation")
        return .notStopped
    }

    func turnOnLoginItem() async -> Bool {
        false
    }

    func deleteRecord() async -> UninstallRecordDeletion {
        .failed
    }

    func deleteCaches() async -> Set<UninstallLeftover> {
        []
    }

    func deleteSettings() async -> Bool {
        false
    }

    func prepareLastWindow(moved _: UninstallNotice, notMoved _: UninstallNotice) {}
    func moveAppToTrash() async -> Bool {
        false
    }
}
