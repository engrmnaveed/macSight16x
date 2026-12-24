// SPDX-License-Identifier: Apache-2.0

import SightExplain
@testable import SightPresentation
import Testing

/// What ends about updates before Sight removes itself or quits, how long that is waited for, and how they go on.
///
/// Most waits here may take an hour, so that only the right word ends them. Where that word never comes, the time
/// limit ends the test.
@Suite(.timeLimit(.minutes(5)))
@MainActor
struct AppUpdatesStopTests {
    @Test func `with nothing under way updates stop at once and go on afterwards`() async throws {
        try await UpdateCopy.with { copy in
            copy.updates.handle(.launched)
            #expect(await copy.updates.stopUpdates(within: .zero))
            #expect(copy.mac.calls == [.start, .stop])
            copy.updates.resumeUpdates()
            #expect(copy.mac.calls == [.start, .stop, .start])
        }
    }

    /// The word that the download has stopped comes later, and the limit is far away: only the word ends the wait.
    @Test func `a download is cancelled and its end is waited for`() async throws {
        try await UpdateCopy.with { copy in
            copy.beginDownload()
            copy.mac.answersToCancel = [.ended]
            #expect(await copy.updates.stopUpdates(within: .seconds(3600)))
            #expect(copy.mac.calls.suffix(3) == [.closeWindow, .cancel, .stop])
        }
    }

    /// As at a quit with the offer still in the window: put off, it would be installed as Sight quits.
    @Test func `a version that was found ready is given up`() async throws {
        try await UpdateCopy.with { copy in
            copy.updates.press(.update)
            copy.mac.report(.found(UpdateFixtures.readyOffer, date: UpdateFixtures.now))
            copy.mac.answersToAbandon = [.ended]
            #expect(await copy.updates.stopUpdates(within: .seconds(3600)))
            #expect(copy.mac.calls.suffix(3) == [.closeWindow, .abandon, .stop])
        }
    }

    @Test func `an update that gets ready while it is waited for is given up`() async throws {
        try await UpdateCopy.with { copy in
            copy.beginDownload()
            copy.mac.report(.progressed(.unpacking))
            copy.mac.answersToAbandon = [.ended]
            let hasEnded = try await Self.answer(of: copy) { _ in copy.mac.report(.ready) }
            #expect(hasEnded)
            #expect(copy.mac.calls.suffix(3) == [.closeWindow, .abandon, .stop])
        }
    }

    /// The limit has passed and it is still unpacking. Sight stays, and the update the person agreed to goes on.
    @Test func `an update that unpacks for too long keeps Sight, and is installed`() async throws {
        try await UpdateCopy.with { copy in
            copy.beginDownload()
            copy.mac.report(.progressed(.unpacking))
            #expect(await !copy.updates.stopUpdates(within: .zero))
            copy.updates.resumeUpdates()
            copy.mac.report(.ready)
            #expect(copy.mac.calls.last == .installAndReopen)
            #expect(copy.updates.uninstallStage == .beingInstalled)
            // The library asks Sight to quit now, and this answer comes at once.
            let calls = copy.mac.calls
            #expect(await !copy.updates.stopUpdates(within: .seconds(3600)))
            #expect(copy.mac.calls == calls)
        }
    }

    @Test func `the wait ends when its task is cancelled`() async throws {
        try await UpdateCopy.with { copy in
            copy.beginDownload()
            copy.mac.report(.progressed(.unpacking))
            let hasEnded = try await Self.answer(of: copy) { $0.cancel() }
            #expect(!hasEnded)
        }
    }

    /// What a stop answers when this is done to it while it waits, which it may do for an hour.
    ///
    /// It waits in a task of its own, and the test's limit does not reach that one. So its answer comes through a
    /// stream, and the limit ends the wait for it whatever the stop does.
    private static func answer(
        of copy: UpdateCopy, meanwhile: (Task<Void, Never>) -> Void
    ) async throws -> Bool {
        let (answers, continuation) = AsyncStream.makeStream(of: Bool.self)
        let stopping = Task {
            let answer = await copy.updates.stopUpdates(within: .seconds(3600))
            continuation.yield(answer)
        }
        defer { stopping.cancel() }
        while !copy.updates.model.isStopped {
            try Task.checkCancellation()
            await Task.yield()
        }
        meanwhile(stopping)
        for await answer in answers {
            return answer
        }
        throw CancellationError()
    }
}
