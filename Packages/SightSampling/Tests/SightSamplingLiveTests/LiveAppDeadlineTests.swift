// SPDX-License-Identifier: Apache-2.0

import Dispatch
import Foundation
import SightActorsCore
import SightCore
import SightSampling
@testable import SightSamplingLive
import Synchronization
import Testing

/// Empty folders and scripted checks only. No program is made or run.
@Suite(.timeLimit(.minutes(10)))
struct LiveAppDeadlineTests {
    final class Script: Sendable {
        let gate = DispatchSemaphore(value: 0)
        let calls = Mutex<[AppleAnchorCheck.Extent]>([])
        let (started, start) = AsyncStream<Void>.makeStream()
        let clock = SigningTestClock()
        let checks: SignatureChecks
        let folder = FileManager.default.temporaryDirectory.appending(path: "sight-limit-" + UUID().uuidString)

        init() throws {
            checks = SignatureChecks(clock: clock)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        }

        func place(_ index: Int, strict: Bool = false) throws -> String {
            let url = folder.appending(path: "Example\(index)" + (strict ? "" : ".app"))
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            return try #require(AppPlace(url)?.path)
        }

        var reader: LiveAppReader {
            LiveAppReader(checks: checks) { [self] url, extent in
                calls.withLock { $0.append(extent) }
                start.yield()
                gate.wait()
                return AppleAnchorCheck.AppOnDisk(
                    signature: .init(
                        identifier: "com.example.browser", teamIdentifier: "EXAMPLETM1", isPlatformBinary: false,
                        isAdHoc: false, validity: .anchoredToApple
                    ),
                    passedStrictCheck: true, program: url.appending(path: "Contents/MacOS/Example"), properties: nil
                )
            }
        }

        func expire() async {
            #expect(await started.contains { true })
            clock.advance(.seconds(10))
        }

        func finish() {
            for _ in 0 ..< 5 {
                gate.signal()
            }
            try? FileManager.default.removeItem(at: folder)
        }
    }

    @Test func `a blocked place lookup leaves the other list reading free to find its app`() async throws {
        let script = try Script()
        defer { script.finish() }
        let place = try script.place(1)
        let first = Task {
            await LiveAppReader.resolve {
                script.start.yield()
                script.gate.wait()
            }
        }
        #expect(await script.started.contains { true })
        let reader = LiveAppReader(checks: script.checks) { _, _ in nil }
        await withTaskCancellationHandler {
            #expect(await reader.app(at: URL(filePath: place))?.place == ObservedString(place))
            script.gate.signal()
        } onCancel: {
            script.gate.signal()
        }
        await first.value
    }

    @Test func `a copy, the default and a kept app keep only their places, then no more checks start`() async throws {
        let script = try Script()
        defer { script.finish() }
        let reader = script.reader
        for index in 1 ... 3 {
            let place = try script.place(index)
            let url = URL(filePath: place)
            let path = ObservedString(place)
            let unread = InstalledApp(uncheckedAt: path, name: ObservedString("Example\(index)"))
            let task = Task {
                switch index {
                case 1: await reader.app(at: url)
                case 2: await reader.defaultBrowser(named: url) == .app(unread) ? unread : nil
                default: await reader.currentApp(at: path)
                }
            }
            await script.expire()
            #expect(await task.value == unread)
            #expect(await script.reader.app(at: url) == unread, "a second list cannot ask again while still out")
        }
        let fourth = try script.place(4)
        let limited = await reader.app(at: URL(filePath: fourth))
        #expect(limited?.place == ObservedString(fourth) && limited?.checkWasLimited == true)
        #expect(await reader.currentApp(at: ObservedString(fourth)) == limited)
        #expect(script.calls.withLock { $0 } == [.ownProgram, .ownProgram, .ownProgram])
        let queue = SigningQueue(reader: AnsweringSigningReader(first: [nil]), checks: script.checks)
        #expect(queue.results().isPaused)
        queue.plan([SigningQueueTests.request(7)], budget: SigningQueueTests.unlimited)
        script.gate.signal()
        #expect(await SigningQueueTests.isIdle(queue))
        #expect(queue.counts.signed == 1 && !queue.results().isPaused)
        script.gate.signal()
        script.gate.signal()
        while script.checks.lateApps < 3, !Task.isCancelled {
            await Task.yield()
        }
        #expect(script.checks.leftBehind.isEmpty && script.checks.lateApps == 3)
    }

    @Test func `a finished check that could not read the app is distinct from one that hit the limit`() async throws {
        let script = try Script()
        defer { script.finish() }
        let reader = LiveAppReader(checks: script.checks) { _, _ in nil }
        let place = try ObservedString(script.place(1))
        let app = try #require(await reader.currentApp(at: place))
        #expect(app.place == place && app.signing == nil && !app.checkWasLimited)
        #expect(await reader.app(at: URL(filePath: place.untrusted)) == app)
    }

    @Test func `a default folder cannot pass the strict check on a timeout`() async throws {
        let script = try Script()
        defer { script.finish() }
        let url = try URL(filePath: script.place(1, strict: true))
        let task = Task { await script.reader.defaultBrowser(named: url) }
        await script.expire()
        #expect(await task.value == .notOneApp)
        #expect(script.calls.withLock { $0 } == [.everything])
        script.gate.signal()
        while script.checks.lateApps == 0, !Task.isCancelled {
            await Task.yield()
        }
        #expect(script.checks.leftBehind.isEmpty && script.checks.lateApps == 1)
    }
}
