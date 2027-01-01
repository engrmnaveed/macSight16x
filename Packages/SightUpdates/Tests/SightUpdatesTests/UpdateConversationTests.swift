// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
import SightPresentation
@testable import SightUpdates
import Sparkle
import Testing

/// What Sight answers the library in the parts of an update that no test may run: from a whole download on, the
/// library starts its installer. The library is made up here, by the calls it makes.
@MainActor
struct UpdateConversationTests {
    /// A conversation, everything it reported and every answer it gave.
    @MainActor
    private final class Talk {
        private(set) var reports: [UpdateModel.Report] = []
        var answers: [SPUUserUpdateChoice] = []
        var cancellations = 0
        var isAutomatic = true
        var time = ContinuousClock.now
        private(set) var conversation: UpdateConversation! // Made at once, and it needs `self`.

        init(storage: any SettingsStorage = MemoryStorage()) {
            conversation = UpdateConversation(
                address: URL(filePath: "/"), storage: storage,
                report: { [weak self] in self?.reports.append($0) },
                isAutomatic: { [weak self] in self?.isAutomatic == true },
                now: { [weak self] in self?.time ?? .now }
            )
        }

        func find(version: String = "1.0.1", build: String = "4", isOnlyNews: Bool = false, isReady: Bool = false) {
            conversation.take(.init(
                version: version, build: build, notes: nil, isOnlyNews: isOnlyNews, isReady: isReady,
                reply: { [weak self] in self?.answers.append($0) }
            ))
        }

        func getReady() {
            conversation.showReady { [weak self] in self?.answers.append($0) }
        }
    }

    /// An updater that is made and never started, for the calls that name one.
    private static func updater(for talk: Talk) -> SPUUpdater {
        SPUUpdater(
            hostBundle: UpdateLibrary.bundle, applicationBundle: UpdateLibrary.bundle, userDriver: talk.conversation,
            delegate: talk.conversation
        )
    }
}

// MARK: - The time for a check

extension UpdateConversationTests {
    @Test func `a cancellation handed over after the limit is used at once`() throws {
        let talk = Talk()
        let updater = Self.updater(for: talk)
        talk.conversation.limit = CheckLimit(since: talk.time, sleep: { _ in }, wake: {})
        talk.conversation.asked()
        talk.time += .seconds(120)
        #expect(!talk.conversation.isInTime())
        #expect(talk.reports == [.failed(.noAnswer)])
        try talk.conversation.updater(updater, mayPerform: .updates)
        talk.conversation.showUserInitiatedUpdateCheck { talk.cancellations += 1 }
        #expect(talk.cancellations == 1)
        talk.conversation.updater(updater, didFinishUpdateCycleFor: .updates, error: nil)
        #expect(talk.reports == [.failed(.noAnswer), .ended])
    }

    @Test func `a daily check that answers a waiting press takes away its limit`() throws {
        let talk = Talk()
        talk.conversation.limit = CheckLimit(since: talk.time, sleep: { _ in }, wake: {})
        try talk.conversation.updater(Self.updater(for: talk), mayPerform: .updatesInBackground)
        talk.time += .seconds(3600)
        #expect(talk.conversation.isInTime())
        #expect(talk.reports == [.began])
    }

    /// A reply at the limit can run before the alarm, especially after sleep. Even a signed list that the
    /// library mentioned before that reply must not reset the count of days or change the newest known version.
    @Test(arguments: [Duration.seconds(120), .seconds(3600)])
    func `a late answer itself ends the wait and cancellation happens only once`(elapsed: Duration) throws {
        let talk = Talk()
        let updater = Self.updater(for: talk)
        talk.conversation.loaded(isSigned: false) { nil }
        talk.conversation.updater(updater, didFinishUpdateCycleFor: .updates, error: nil)
        talk.time += UnsignedLists.wait
        talk.conversation.limit = CheckLimit(since: talk.time, sleep: { _ in }, wake: {})
        try talk.conversation.updater(updater, mayPerform: .updates)
        talk.conversation.showUserInitiatedUpdateCheck { talk.cancellations += 1 }
        talk.conversation.loaded(isSigned: true) { UpdateRelease(version: "3.0.0", build: "200") }
        talk.time += elapsed
        talk.find()
        #expect(!talk.conversation.isInTime())
        talk.conversation.showDownloadInitiated { talk.answers.append(.dismiss) }
        talk.conversation.updater(updater, didFinishUpdateCycleFor: .updates, error: nil)
        talk.conversation.close()
        #expect(talk.reports == [.failed(.listNotSigned), .ended, .failed(.noAnswer), .ended])
        var days = talk.conversation.unsigned
        let stillUnsigned = days.sawUnsigned(at: talk.time)
        #expect(stillUnsigned)
        #expect(talk.answers == [.dismiss, .dismiss])
        #expect(talk.cancellations == 1)
    }

    @Test func `a check cannot be cancelled after the answer or during a download`() throws {
        let talk = Talk()
        let updater = Self.updater(for: talk)
        talk.conversation.limit = CheckLimit(since: talk.time, sleep: { _ in }, wake: {})
        try talk.conversation.updater(updater, mayPerform: .updates)
        talk.conversation.showUserInitiatedUpdateCheck { talk.cancellations += 1 }
        talk.time += .seconds(120) - .nanoseconds(1)
        talk.find()
        talk.time += .seconds(3600)
        #expect(talk.conversation.isInTime())
        talk.conversation.download()
        talk.conversation.showDownloadInitiated { talk.cancellations += 10 }
        #expect(talk.conversation.isInTime())
        #expect(talk.answers == [.install] && talk.cancellations == 0)
        talk.conversation.close()
        #expect(talk.cancellations == 10)
    }
}

// MARK: - A release that was found

extension UpdateConversationTests {
    @Test func `putting off leaves the version to be found again`() {
        let talk = Talk()
        talk.find()
        #expect(talk.reports.last?.offer?.isReady == false)
        talk.conversation.putOff()
        #expect(talk.answers == [.dismiss])
    }

    /// The installation of this one began in an earlier run. "Dismiss" would leave it to be installed when Sight quits.
    @Test func `giving up one that was found ready cancels its installation`() {
        let talk = Talk()
        talk.find(isReady: true)
        #expect(talk.reports.last?.offer?.isReady == true)
        talk.conversation.abandon()
        #expect(talk.answers == [.skip])
    }

    @Test func `one that was found ready is installed when the person agrees`() {
        let talk = Talk()
        talk.find(isReady: true)
        talk.conversation.installAndReopen()
        #expect(talk.answers == [.install])
        #expect(talk.conversation.phase == .installing)
    }

    /// The library knows other shapes of a version than Sight's.
    @Test(arguments: [("1.0", "4"), ("1.0.1", "4.1"), ("", "")], [false, true])
    func `what can't be read is no update`(release: (version: String, build: String), isReady: Bool) {
        let talk = Talk()
        talk.find(version: release.version, build: release.build, isReady: isReady)
        #expect(talk.reports == [.failed(.noAnswer)])
        #expect(talk.answers == [isReady ? .skip : .dismiss])
    }

    /// It is out, and there is no file to fetch.
    @Test func `a release that is only news with a link is out of reach`() {
        let talk = Talk()
        talk.find(isOnlyNews: true)
        #expect(talk.reports.count == 1)
        #expect(talk.reports.first?.beyond?.release == UpdateRelease(version: "1.0.1", build: "4"))
        #expect(talk.reports.first?.beyond?.obstacle == .notSaid)
        #expect(talk.answers == [.dismiss])
    }

    // MARK: - An update under way

    @Test func `a whole update goes from the download to the installation`() {
        let talk = Talk()
        talk.find()
        talk.conversation.download()
        talk.conversation.showDownloadInitiated { talk.cancellations += 1 }
        talk.conversation.showDownloadDidReceiveExpectedContentLength(1000)
        talk.conversation.showDownloadDidReceiveData(ofLength: 400)
        talk.conversation.showDownloadDidReceiveData(ofLength: 600)
        talk.conversation.showDownloadDidStartExtractingUpdate()
        talk.conversation.showExtractionReceivedProgress(0.5)
        talk.getReady()
        talk.conversation.installAndReopen()
        talk.conversation.showInstallingUpdate(withApplicationTerminated: false) {}
        #expect(talk.reports.dropFirst() == [
            .progressed(.downloading(received: 0, expected: nil)),
            .progressed(.downloading(received: 400, expected: 1000)),
            .progressed(.downloading(received: 1000, expected: 1000)),
            .progressed(.unpacking), .ready, .progressed(.installing),
        ])
        #expect(talk.answers == [.install, .install])
        #expect(talk.cancellations == 0)
    }

    /// "Skip" is not kept as a skipped version here, and "dismiss" would install the update when Sight quits.
    @Test func `giving up an update that is ready cancels its installation`() {
        let talk = Talk()
        talk.find()
        talk.conversation.download()
        talk.getReady()
        talk.conversation.abandon()
        #expect(talk.answers == [.install, .skip])
    }

    /// Whether the person or an uninstall stops it, and whether the library has said by then how it can be stopped.
    @Test(arguments: [true, false])
    func `a download is stopped once`(isEarly: Bool) {
        let talk = Talk()
        talk.find()
        talk.conversation.download()
        if isEarly {
            talk.conversation.cancel()
        }
        talk.conversation.showDownloadInitiated { talk.cancellations += 1 }
        talk.conversation.cancel()
        talk.conversation.cancel()
        #expect(talk.cancellations == 1)
        #expect(talk.answers == [.install])
    }

    /// The library may not be told to stop a download that is whole, and goes on to say that it is ready.
    @Test func `stopping comes too late once the new version is unpacked`() {
        let talk = Talk()
        talk.find()
        talk.conversation.download()
        talk.conversation.showDownloadInitiated { talk.cancellations += 1 }
        talk.conversation.showDownloadDidStartExtractingUpdate()
        talk.conversation.cancel()
        #expect(talk.cancellations == 0)
    }

    /// A download that was stopped does not stop the next one.
    @Test func `the next download begins afresh`() {
        let talk = Talk()
        for _ in 1 ... 2 {
            talk.find()
            talk.conversation.download()
            talk.conversation.showDownloadInitiated { talk.cancellations += 1 }
            #expect(talk.reports.last == .progressed(.downloading(received: 0, expected: nil)))
            talk.conversation.cancel()
        }
        #expect(talk.cancellations == 2)
    }

    /// The library tells of every piece that arrives, thousands of them.
    @Test func `a download is told of in steps`() {
        let talk = Talk()
        talk.conversation.showDownloadInitiated {}
        talk.conversation.showDownloadDidReceiveExpectedContentLength(10_000_000)
        for _ in 1 ... 10000 {
            talk.conversation.showDownloadDidReceiveData(ofLength: 1000)
        }
        #expect(talk.reports.count == 102)
        #expect(talk.reports.last == .progressed(.downloading(received: 10_000_000, expected: 10_000_000)))
    }

    /// The lengths come from the server, and need not be true.
    @Test(arguments: [0, 1, .max] as [UInt64])
    func `no length that a server claims stops Sight`(claimed: UInt64) {
        let talk = Talk()
        talk.conversation.showDownloadInitiated {}
        talk.conversation.showDownloadDidReceiveExpectedContentLength(claimed)
        for length in [0, 5_000_000, UInt64.max, UInt64.max] {
            talk.conversation.showDownloadDidReceiveData(ofLength: length)
        }
        #expect(talk.reports.last == .progressed(.downloading(
            received: .max, expected: claimed == 0 ? nil : Int64(clamping: claimed)
        )))
    }

    // MARK: - Whether a check may be made

    /// The library looks after itself for a moment before a check of its own, and the person can turn the switch off
    /// meanwhile. It then tells of an end, and nothing of it is handed on.
    @Test func `a check of the library's own is refused with the switch off, and nothing is said of it`() throws {
        let talk = Talk()
        let updater = Self.updater(for: talk)
        talk.isAutomatic = false
        for check in [SPUUpdateCheck.updatesInBackground, .updateInformation] {
            #expect(throws: (any Error).self) { try talk.conversation.updater(updater, mayPerform: check) }
            talk.conversation.updater(updater, didAbortWithError: CocoaError(.userCancelled))
            talk.conversation.updater(updater, didFinishUpdateCycleFor: check, error: CocoaError(.userCancelled))
        }
        #expect(talk.reports.isEmpty)
        // The person's own check is made whatever the switch says, and its end is told.
        try talk.conversation.updater(updater, mayPerform: .updates)
        talk.conversation.updater(updater, didFinishUpdateCycleFor: .updates, error: nil)
        #expect(talk.reports == [.ended])
        talk.isAutomatic = true
        try talk.conversation.updater(updater, mayPerform: .updatesInBackground)
        #expect(talk.reports == [.ended, .began])
    }

    // MARK: - After the end

    @Test func `a paused daily check can neither take a new question nor keep an answer`() throws {
        let talk = Talk()
        let updater = Self.updater(for: talk)
        try talk.conversation.updater(updater, mayPerform: .updatesInBackground)
        talk.conversation.isPaused = true
        for check in [SPUUpdateCheck.updates, .updatesInBackground, .updateInformation] {
            #expect(throws: (any Error).self) { try talk.conversation.updater(updater, mayPerform: check) }
        }
        talk.conversation.loaded(isSigned: false) {
            Issue.record("Read a release while paused")
            return nil
        }
        talk.find()
        talk.find(isReady: true)
        talk.conversation.updater(updater, didFinishUpdateCycleFor: .updatesInBackground, error: nil)
        var days = talk.conversation.unsigned
        let accepts = days.sawUnsigned(at: talk.time + UnsignedLists.wait)
        #expect(!accepts && talk.conversation.check == nil)
        #expect(talk.answers == [.dismiss, .skip])
        #expect(talk.reports == [.began])
    }

    @Test(arguments: [true, false])
    func `a late daily check cleans on resume and writes nothing after permanent shutdown`(removing: Bool) throws {
        let memory = MemoryStorage()
        let storage = ClosingSettings(memory)
        let talk = Talk(storage: storage)
        let updater = Self.updater(for: talk)
        try talk.conversation.updater(updater, mayPerform: .updatesInBackground)
        talk.conversation.isPaused = true
        if removing {
            storage.close()
        } else {
            talk.conversation.isPaused = false
            memory.keep(.text("4"), forKey: "SUSkippedVersion")
        }
        talk.conversation.updater(updater, didFinishUpdateCycleFor: .updatesInBackground, error: nil)
        #expect(memory.own["SUSkippedVersion"] == nil)
        #expect(memory.own.count == (removing ? 0 : 3))
        #expect(talk.reports == (removing ? [.began] : [.began, .ended]))
    }

    /// The library can go on for a moment with an updater that Sight has let go. Whatever it was about to do comes to
    /// nothing: no check, no download, and above all no installation.
    @Test func `once it is closed everything is answered with a no, and nothing is said`() {
        let talk = Talk()
        let updater = Self.updater(for: talk)
        talk.conversation.close()
        for check in [SPUUpdateCheck.updates, .updatesInBackground, .updateInformation] {
            #expect(throws: (any Error).self) { try talk.conversation.updater(updater, mayPerform: check) }
        }
        talk.find()
        talk.find(isReady: true)
        talk.getReady()
        talk.conversation.showDownloadInitiated { talk.cancellations += 1 }
        #expect(talk.answers == [.dismiss, .skip, .skip])
        #expect(talk.cancellations == 1)
        #expect(talk.reports.isEmpty)
    }

    @Test func `what waits for an answer gets it when the conversation is closed`() {
        for (isReady, answer) in [(false, SPUUserUpdateChoice.dismiss), (true, .skip)] {
            let talk = Talk()
            talk.find(isReady: isReady)
            talk.conversation.close()
            talk.conversation.installAndReopen()
            #expect(talk.answers == [answer])
        }
        let talk = Talk()
        talk.getReady()
        talk.conversation.close()
        #expect(talk.answers == [.skip])
    }

    /// The library waits for these before it goes on, and shows nothing itself.
    @Test func `what the library would show is taken note of at once`() {
        let talk = Talk()
        var notes = 0
        talk.conversation.showUpdateNotFoundWithError(CocoaError(.fileNoSuchFile)) { notes += 1 }
        talk.conversation.showUpdaterError(CocoaError(.fileNoSuchFile)) { notes += 1 }
        talk.conversation.showUpdateInstalledAndRelaunched(true) { notes += 1 }
        #expect(notes == 3)
        #expect(talk.reports.isEmpty)
    }
}
