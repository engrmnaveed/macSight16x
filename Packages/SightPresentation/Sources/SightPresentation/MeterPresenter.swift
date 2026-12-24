// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightUI

/// Limits of the meter's presenter that do not depend on its display.
public enum MeterPresenterLimits {
    /// The most images kept, one per picture and Increase Contrast setting: "a few dozen" (spike S5 §6.3).
    public static let images = 32
}

/// Puts the meter on its display, touching the display only when what it shows changes (spike S5 §6, §10).
///
/// The presenter keeps the last thing shown: the picture, Increase Contrast and the accessibility label. Readings
/// that give the same picture, a change of the bar's appearance (the image is a template) and anything else that
/// leaves those three alone do not reach the display, not even as the same image again: S5 measured that as costly
/// as a new one. The label is set only together with the picture, and says how many agents and bots run: a fifth one
/// changes it and leaves the picture as it is, which costs one more update of the item. Images are kept by key, at
/// most `MeterPresenterLimits.images`.
///
/// The app makes one presenter, gives it the readings once per sampler wakeup, and tells it when Increase Contrast
/// changes and whether the meter can be seen. While it cannot be seen, the presenter keeps working the picture out,
/// so damping and the network peak stay current, but leaves the display alone (spike S5 §6.7). It does not keep its
/// display alive.
@MainActor
public final class MeterPresenter<Display: MeterDisplay> {
    /// What is on the display.
    private struct Shown: Equatable {
        let image: MeterImageKey
        let label: String
    }

    private weak var display: Display?
    private let isDemo: Bool
    private let readsConnections: Bool
    private let formatter: SightFormatter
    /// The label for the rows shown and the count of agents last given.
    private var label: String
    private var agents: Observed<RunningAgents>?
    private var increasedContrast: Bool
    private var canBeSeen = true
    private var quantizer = MeterQuantizer()
    /// Every row's level as last worked out, or `nil` before the first readings.
    private var levels: MeterLevels?
    /// The rows shown, from the top.
    private var rows = MeterArrangement.standard.shown
    private var images = MeterImageCache<Display.Image>(limit: MeterPresenterLimits.images)
    private var shown: Shown?

    /// The latest picture, or `nil` before the first readings. Glance's header draws the same one.
    public var picture: MeterPicture? {
        levels.map { MeterPicture($0, showing: rows) }
    }

    /// Makes a presenter for a display. The label says demo mode in demo mode, "vitals only" while the build has no
    /// source of connections, and how many agents and bots run where the readings do and the meter has their row
    /// (`GlanceStatusText`), the number as `formatter` writes it: by the person's own settings unless told otherwise.
    public init(
        display: Display,
        isDemo: Bool,
        readsConnections: Bool = false,
        increasedContrast: Bool,
        formatter: SightFormatter = SightFormatter(
            locale: .autoupdatingCurrent,
            calendar: .autoupdatingCurrent,
            timeZone: .autoupdatingCurrent
        )
    ) {
        self.display = display
        self.isDemo = isDemo
        self.readsConnections = readsConnections
        self.formatter = formatter
        label = GlanceStatusText.statusItemLabel(isDemo: isDemo, readsConnections: readsConnections)
        self.increasedContrast = increasedContrast
    }

    /// Fills the network row's peak from the hour the sampler already holds. Call it once, before the first readings.
    public func recordNetworkHour(received: VitalSeries, sent: VitalSeries, now: Date) {
        quantizer.recordNetworkHour(received: received, sent: sent, now: now)
    }

    /// Forgets the network row's peak, as when the hour it came from is erased. The picture shown stays until the next
    /// readings.
    public func forgetNetworkHour() {
        quantizer.forgetNetworkHour()
    }

    /// Works out the picture from one wakeup's readings, and shows it if anything shown changed.
    public func present(_ readings: MeterReadings) {
        levels = quantizer.levels(for: readings)
        if readings.agents != agents {
            agents = readings.agents
            nameAgain()
        }
        showIfChanged()
    }

    /// Takes the rows a person chose, from the top, and shows the meter with them at once, from the levels it has.
    func setRows(_ rows: [MeterRow]) {
        self.rows = rows
        nameAgain()
        showIfChanged()
    }

    /// Makes the label again. It counts agents only while the meter has their row: a row turned off is not told of.
    private func nameAgain() {
        let running = rows.contains(.agents) ? agents : nil
        label = GlanceStatusText.statusItemLabel(
            isDemo: isDemo, readsConnections: readsConnections, running: running, formatter: formatter
        )
    }

    /// Takes the Increase Contrast setting, and shows the meter again only if it changed and a picture is shown.
    public func setIncreasedContrast(_ isOn: Bool) {
        increasedContrast = isOn
        showIfChanged()
    }

    /// Takes whether the meter can be seen. Once it can again, the latest picture is shown if it is not the one on the
    /// display.
    public func setCanBeSeen(_ canBeSeen: Bool) {
        self.canBeSeen = canBeSeen
        showIfChanged()
    }

    private func showIfChanged() {
        guard canBeSeen, let picture, let display else { return }
        let next = Shown(image: MeterImageKey(picture: picture, increasedContrast: increasedContrast), label: label)
        guard next != shown else { return }
        let image = images.image(for: next.image) { display.makeImage(for: next.image) }
        display.show(image, accessibilityLabel: next.label)
        shown = next
    }
}
