// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
@testable import SightPresentation
import SightUI
import Testing

/// A display that counts what it is asked to do. Its "image" is the key it was made for.
@MainActor
final class CountingDisplay: MeterDisplay {
    /// The keys images were made for, in order.
    private(set) var made: [MeterImageKey] = []

    /// Each assignment: the image and the label shown with it.
    private(set) var shown: [(image: MeterImageKey, label: String)] = []

    func makeImage(for key: MeterImageKey) -> MeterImageKey {
        made.append(key)
        return key
    }

    func show(_ image: MeterImageKey, accessibilityLabel: String) {
        shown.append((image, accessibilityLabel))
    }
}

/// Spike S5 §6 and §10: every update of the status item costs a full redraw, whatever the picture, so the item is
/// touched only when what it shows changes. A counting display stands in for it.
@Suite(.hangCeiling)
@MainActor
struct MeterPresenterTests {
    typealias Fix = Meter

    /// A presenter on a fresh counting display, live, without Increase Contrast.
    static func presenter(isDemo: Bool = false) -> (MeterPresenter<CountingDisplay>, CountingDisplay) {
        let display = CountingDisplay()
        return (MeterPresenter(display: display, isDemo: isDemo, increasedContrast: false), display)
    }

    @Test func `the first readings are shown once`() {
        let (presenter, display) = Self.presenter()
        presenter.present(Fix.readings(at: Fix.start))
        #expect(display.shown.count == 1)
        #expect(presenter.picture == MeterPicture(cpu: 1, memory: 2, network: 4, agents: 0))
    }

    @Test func `nothing is shown before the first readings`() {
        let (presenter, display) = Self.presenter()
        presenter.setIncreasedContrast(true)
        #expect(display.shown.isEmpty)
        #expect(presenter.picture == nil)
    }

    @Test func `an hour of steady readings is one assignment`() {
        let (presenter, display) = Self.presenter()
        for second in 0 ..< 3600 {
            presenter.present(Fix.readings(at: Fix.at(second)))
        }
        #expect(display.shown.count == 1)
        #expect(display.made.count == 1)
    }

    @Test func `an hour of CPU wavering 2 points around 25 percent is one assignment`() {
        let (presenter, display) = Self.presenter()
        for second in 0 ..< 3600 {
            presenter.present(Fix.readings(at: Fix.at(second), cpu: second.isMultiple(of: 2) ? 0.23 : 0.27))
        }
        #expect(display.shown.count == 1)
    }

    @Test func `a step change is one more assignment`() {
        let (presenter, display) = Self.presenter()
        for second in 0 ..< 600 {
            presenter.present(Fix.readings(at: Fix.at(second), cpu: second < 300 ? 0.23 : 0.60))
        }
        #expect(display.shown.count == 2)
        #expect(display.shown.map(\.image.picture.rows[0]) == [1, 3])
    }

    /// A wakeup reads CPU, memory and network together; the picture is worked out once from all three.
    @Test func `a wakeup in which every row changes is one assignment`() {
        let (presenter, display) = Self.presenter()
        presenter.present(Fix.readings(at: Fix.start))
        presenter.present(Fix.readings(at: Fix.at(1), cpu: 0.9, memory: 0.3, pressure: .high, received: 0, sent: 0))
        #expect(display.shown.count == 2)
        #expect(display.shown.last?.image.picture == MeterPicture(cpu: 4, memory: 4, network: 0, agents: 0))
    }

    /// A template image takes the bar's appearance from the system, so a change of appearance gives the presenter
    /// nothing new. At most the same readings come again.
    @Test func `the same readings again, as after a change of appearance, assign nothing`() {
        let (presenter, display) = Self.presenter()
        let readings = Fix.readings(at: Fix.start)
        presenter.present(readings)
        presenter.present(readings)
        presenter.present(readings)
        #expect(display.shown.count == 1)
    }

    @Test func `turning Increase Contrast on or off is one assignment each, and repeating it none`() {
        let (presenter, display) = Self.presenter()
        presenter.present(Fix.readings(at: Fix.start))
        presenter.setIncreasedContrast(true)
        presenter.setIncreasedContrast(true)
        #expect(display.shown.count == 2)
        #expect(display.shown.last?.image.increasedContrast == true)
        presenter.setIncreasedContrast(false)
        #expect(display.shown.count == 3)
        #expect(display.shown.last?.image.increasedContrast == false)
    }

    /// S5 §6.6: the accessibility text changes only together with the picture, in the same assignment.
    @Test func `the label is set only with the picture`() {
        let (presenter, display) = Self.presenter()
        for second in 0 ..< 120 {
            presenter.present(Fix.readings(at: Fix.at(second), cpu: second < 60 ? 0.23 : 0.9))
        }
        #expect(display.shown.count == 2)
        #expect(display.shown.allSatisfy { $0.label == GlanceStatusText.statusItemLabel(isDemo: false) })
    }

    /// Spike S5 §6.7: while the meter cannot be seen, the item is left alone; the picture is still worked out, so once
    /// it can be seen the latest one is shown, once.
    @Test func `while the meter cannot be seen the item is left alone, then shown once`() {
        let (presenter, display) = Self.presenter()
        presenter.present(Fix.readings(at: Fix.start, cpu: 0.23))
        presenter.setCanBeSeen(false)
        for second in 1 ..< 60 {
            presenter.present(Fix.readings(at: Fix.at(second), cpu: second.isMultiple(of: 2) ? 0.9 : 0.6))
        }
        presenter.setIncreasedContrast(true)
        #expect(display.shown.count == 1)
        #expect(presenter.picture?.rows[0] == 3)
        presenter.setCanBeSeen(true)
        presenter.setCanBeSeen(true)
        #expect(display.shown.count == 2)
        #expect(display.shown.last?.image.picture == presenter.picture)
        #expect(display.shown.last?.image.increasedContrast == true)
    }

    @Test func `a picture that is back to what is shown when the meter is seen again is not shown again`() {
        let (presenter, display) = Self.presenter()
        presenter.present(Fix.readings(at: Fix.start, cpu: 0.23))
        presenter.setCanBeSeen(false)
        presenter.present(Fix.readings(at: Fix.at(1), cpu: 0.9))
        presenter.present(Fix.readings(at: Fix.at(2), cpu: 0.2))
        presenter.setCanBeSeen(true)
        #expect(display.shown.count == 1)
    }

    @Test func `in demo mode the item says so`() {
        let (presenter, display) = Self.presenter(isDemo: true)
        presenter.present(Fix.readings(at: Fix.start))
        #expect(display.shown.map(\.label) == [GlanceStatusText.statusItemLabel(isDemo: true)])
    }

    /// S5 §6.3: one image per picture, made once while it is kept.
    @Test func `a picture shown before reuses its image`() {
        let (presenter, display) = Self.presenter()
        presenter.present(Fix.readings(at: Fix.start, cpu: 0.23))
        presenter.present(Fix.readings(at: Fix.at(1), cpu: 0.9))
        presenter.present(Fix.readings(at: Fix.at(2), cpu: 0.2))
        #expect(display.shown.count == 3)
        #expect(display.made.count == 2)
    }

    @Test func `the presenter does not keep its display alive`() {
        var display: CountingDisplay? = CountingDisplay()
        weak let gone = display
        let presenter = display.map { MeterPresenter(display: $0, isDemo: false, increasedContrast: false) }
        display = nil
        #expect(gone == nil)
        // With no display there is nothing to touch, and nothing fails.
        presenter?.present(Fix.readings(at: Fix.start))
    }

    @Test func `at most 32 images are kept, the least recently shown going first`() {
        var cache = MeterImageCache<Int>(limit: MeterPresenterLimits.images)
        var made = 0
        let key = { (index: Int) in
            MeterImageKey(
                picture: MeterPicture(cpu: index % 5, memory: index / 5 % 5, network: index / 25, agents: 0),
                increasedContrast: false
            )
        }
        for index in 0 ..< 40 {
            _ = cache.image(for: key(index)) {
                made += 1
                return index
            }
        }
        #expect(MeterPresenterLimits.images == 32)
        #expect(cache.count == 32)
        #expect(made == 40)
        // The first eight went; the ninth is kept and is now the most recent.
        _ = cache.image(for: key(8)) {
            made += 1
            return 8
        }
        #expect(made == 40)
        _ = cache.image(for: key(0)) {
            made += 1
            return 0
        }
        #expect(made == 41)
        // Adding the first one back pushed out the oldest left, the tenth; the ninth stayed, as it was used.
        _ = cache.image(for: key(8)) {
            made += 1
            return 8
        }
        #expect(made == 41)
        _ = cache.image(for: key(9)) {
            made += 1
            return 9
        }
        #expect(made == 42)
    }
}
