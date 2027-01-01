// SPDX-License-Identifier: Apache-2.0

import Observation
import SightActorsSessions
import SightExplain
import SightFlows
import SightPresentation
import SightStore

@MainActor
@Observable
final class LiveRecord: RecordEraser {
    private let owner: LiveWiring<RealParts>
    private let wiring: VitalsWiring
    private(set) var standing = RecordStanding.opening
    @ObservationIgnored private var reading = 0
    @ObservationIgnored private var deleting = false
    @ObservationIgnored private var visible = false
    @ObservationIgnored var willBegin: (() -> Void)?

    init(_ owner: LiveWiring<RealParts>, wiring: VitalsWiring) {
        self.owner = owner
        self.wiring = wiring
    }

    func show() {
        visible = true
    }

    func hide() {
        visible = false
        reading += 1
    }

    func refresh() async {
        show()
        guard !deleting else { return }
        reading += 1
        let number = reading
        let answer = await owner.record { [weak self] in
            Task { @MainActor in
                guard let self, self.visible else { return }
                await self.refresh()
            }
        }
        if reading == number {
            standing = answer
        }
    }

    func erase() async -> EraseFailure? {
        guard !deleting, wiring.history === owner.parts.history, !wiring.isDemo else { return .other }
        deleting = true
        willBegin?()
        reading += 1
        let failure = await owner.deleteRecord(using: wiring)
        standing = await owner.record()
        deleting = false
        return failure
    }
}

extension LiveWiring where Parts == RealParts {
    @MainActor func beginDay() {
        browserSessions.beginAgain()
    }

    func record(onChange: (@Sendable () -> Void)? = nil) async -> RecordStanding {
        if let onChange {
            recordChanged = onChange
        }
        guard standing != .over else { return .notOpen }
        guard let store = started.store else {
            if standing == .secondCopy {
                return .anotherCopy
            }
            return standing == .starting || standing == .notStarted ? .opening : .notOpen
        }
        await waitForDeletion()
        let leftovers: RecordStanding.Leftovers? = switch await store.flows.cleanup(onChange: recordChanged) {
        case .done, .notOwed: nil
        case .owed: .clearing
        case .failed(.noRoom): .noRoom
        case .failed: .waiting
        }
        let date = try? await store.flows.lastErased()
        return standing == .over ? .notOpen : .open(deleted: date, leftovers: leftovers)
    }

    /// Join only admitted work. An unanswered question about installed apps can outlive the whole act.
    func deleteRecord(using wiring: VitalsWiring) async -> EraseFailure? {
        guard standing != .over, deletion == nil, let store = started.store else { return .other }
        willDelete()
        let start = assembling ? steps : nil
        let install = applying ? latestTurn : nil
        let task = Task {
            await start?.value
            await install?.value
            _ = await edit?.value
            await noting?.value
            await jobs?.value
            let failure = await deleteRecord(in: store, using: wiring)
            deletion = nil
            openingAfterDeletion = standing == .starting || standing == .opening
            if standing != .over {
                if changes.isOwed, !changes.defaultUnknown {
                    _ = takeTurn()
                }
                changed()
                Task { await openRuns() }
            }
            return failure
        }
        deletion = task
        return await task.value
    }

    private func deleteRecord(in store: LiveStore, using wiring: VitalsWiring) async -> EraseFailure? {
        let commit: @MainActor @Sendable () async throws -> Void = {
            try await wiring.erase {
                try await store.flows.eraseEverything(with: store.metrics)
            }
        }
        let finish: @Sendable () async -> Bool = {
            await self.beginDay()
            await store.flows.finishErasing(with: store.metrics)
            return await self.standing != .over
        }
        let work: @Sendable () async throws -> Void = { [sessions = started.sessions] in
            if let sessions {
                try await sessions.forgetEverything(after: commit)
            } else {
                try await commit()
            }
        }
        do {
            if let pipeline = started.pipeline {
                try await pipeline.erase(by: work, then: finish)
            } else {
                try await work()
                _ = await finish()
            }
            return nil
        } catch RecordDeletionError.noRoom {
            return .noRoom
        } catch {
            return .other
        }
    }
}
