// SPDX-License-Identifier: Apache-2.0

import Foundation
import Observation
import SightCore
import SightExplain
import SightUI
import SightVitals

/// Feeds the first run's window with what two of its screens show of this Mac (docs/engineering/views.md §18.5): the
/// four vitals beside the words of the second, and the menu bar's meter on the last.
///
/// It reads each second, and only what the screen shown draws. On the second screen it claims the sources of the four
/// tiles, as Glance does; the meter claims its own. On the other two screens, and while the window cannot be seen, it
/// reads and claims nothing and holds nothing, so a screen never opens on the vitals of a while ago.
@MainActor
@Observable
public final class FirstRunFeed {
    /// What the screen shown draws, or `nil` before the first reading and where it draws nothing of this Mac.
    public private(set) var vitals: GlanceVitalsModel?

    /// What a screen draws of this Mac.
    private enum Part {
        case tiles
        case meter

        init?(_ screen: FirstRunScreen?) {
            switch screen {
            case .vitals: self = .tiles
            case .menuBar: self = .meter
            case .welcome, .connections, nil: return nil
            }
        }
    }

    /// The status that a model of Glance's has. No screen draws it; it is the title of the one with the tiles.
    private static let status = GlanceStatus(sentence: GlanceStatusText.sentence, detail: nil)

    @ObservationIgnored private let provider: any VitalsProvider
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let meter: @MainActor () -> MeterPicture?
    @ObservationIgnored private let claim: @MainActor (AttentionBoard.Claim) -> Void
    @ObservationIgnored private let waitForTurn: @Sendable () async -> Void

    @ObservationIgnored private var part: Part?
    @ObservationIgnored private var turns: Task<Void, Never>?
    /// Counts the changes of what is drawn: what was read for an earlier screen is not shown.
    @ObservationIgnored private var generation = 0

    /// Makes a feed that reads nothing until a screen is shown. The app makes it with `VitalsWiring.makeFirstRunFeed`.
    ///
    /// - Parameters:
    ///   - provider: Where the vitals are read from.
    ///   - now: The provider's clock: the demo clock in demo mode.
    ///   - meter: The menu bar's picture (`MeterPresenter.picture`), or `nil` before its first readings.
    ///   - claim: Tells the attention board what is shown.
    ///   - waitForTurn: Returns once it is time to read again, or when its task is cancelled.
    init(
        provider: any VitalsProvider,
        now: @escaping @Sendable () -> Date,
        meter: @escaping @MainActor () -> MeterPicture?,
        claim: @escaping @MainActor (AttentionBoard.Claim) -> Void,
        waitForTurn: @escaping @Sendable () async -> Void = NowFeed.waitForTurn
    ) {
        self.provider = provider
        self.now = now
        self.meter = meter
        self.claim = claim
        self.waitForTurn = waitForTurn
    }

    /// Takes the screen that can be seen now, or `nil` for none: the window is closed, covered or minimized, or nothing
    /// of Sight's can be seen.
    func show(_ screen: FirstRunScreen?) {
        let next = Part(screen)
        guard next != part else { return }
        part = next
        generation += 1
        turns?.cancel()
        turns = nil
        vitals = nil
        claim(next == .tiles ? AttentionBoard.Claim(sources: MeterSources.all) : .none)
        guard let next else { return }
        takeTurns(next)
    }

    /// Reads now, and again at each turn, until another screen is shown.
    private func takeTurns(_ part: Part) {
        let shownAt = now()
        let current = generation
        turns = Task { [weak self, waitForTurn] in
            while !Task.isCancelled {
                guard await self?.read(part, shownAt: shownAt, generation: current) != nil else { return }
                await waitForTurn()
            }
        }
    }

    private func read(_ part: Part, shownAt: Date, generation current: Int) async {
        switch part {
        case .tiles: await readTiles(shownAt: shownAt, generation: current)
        case .meter: takeMeter(shownAt: shownAt, generation: current)
        }
    }

    private func readTiles(shownAt: Date, generation current: Int) async {
        let readings = await GlanceReadings.read(from: provider, now: now, openedAt: shownAt)
        // Another screen, or none, came while it read.
        guard generation == current else { return }
        claim(AttentionBoard.Claim(sources: MeterSources.all.union([readings.fourthSource])))
        publish(GlanceVitalsModel(
            status: Self.status,
            meter: meter() ?? MeterPicture(cpu: 0, memory: 0, network: 0, agents: 0),
            tiles: readings.tiles,
            now: readings.now
        ))
    }

    /// Takes the picture that the menu bar has. Before it has one, none is made up.
    private func takeMeter(shownAt: Date, generation current: Int) {
        guard generation == current, let picture = meter() else { return }
        publish(GlanceVitalsModel(status: Self.status, meter: picture, tiles: [], now: shownAt))
    }

    private func publish(_ next: GlanceVitalsModel) {
        if next != vitals {
            vitals = next
        }
    }
}

public extension VitalsWiring {
    /// The first run's feed, from this wiring's provider, claiming on `board` under a name of its own. `meter` is the
    /// menu bar's picture.
    func makeFirstRunFeed(
        board: AttentionBoard, meter: @escaping @MainActor () -> MeterPicture?
    ) -> FirstRunFeed {
        FirstRunFeed(
            provider: provider,
            now: now,
            meter: meter,
            claim: { [weak board] in board?.claim($0, for: AttentionBoard.Consumer.firstRun) }
        )
    }
}
