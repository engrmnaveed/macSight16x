// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
@testable import SightPresentation

/// The updater's reports as events, so that a run reads as one list.
extension UpdateModel.Event {
    static let began = Self.updater(.began)
    static let ready = Self.updater(.ready)
    static let ended = Self.updater(.ended)

    /// The offer came before the person as long ago as it takes to be read, and just now.
    static let readOffer = Self.showedOffer(date: UpdateFixtures.now.addingTimeInterval(-UpdateModel.armsAfter))
    static let sawOffer = Self.showedOffer(date: UpdateFixtures.now)

    static func agreed(mayReplace: Bool) -> Self {
        .agreed(mayReplace: mayReplace, date: UpdateFixtures.now)
    }

    static func read(_ newest: UpdateRelease?, isSigned: Bool = true) -> Self {
        .updater(.read(newest: newest, isSigned: isSigned))
    }

    static func nothingNewer(date: Date) -> Self {
        .updater(.nothingNewer(date: date))
    }

    static func outOfReach(_ release: UpdateRelease, _ obstacle: UpdateObstacle, date: Date) -> Self {
        .updater(.outOfReach(release, obstacle, date: date))
    }

    static func found(_ offer: UpdateOffer, date: Date) -> Self {
        .updater(.found(offer, date: date))
    }

    static func failed(_ fault: UpdateFault) -> Self {
        .updater(.failed(fault))
    }

    static func progressed(_ stage: UpdateStage) -> Self {
        .updater(.progressed(stage))
    }
}

/// Made-up releases, moments and copies of Sight for the update tests. No address stands here, and none is asked.
enum UpdateFixtures {
    static let running = release("1.0.0", 3)
    static let next = release("1.0.1", 4)
    static let later = release("1.0.2", 5)

    /// 12 March 2026, 10:02 in UTC, and the day before at 09:02.
    static let now = Date(timeIntervalSince1970: 1_773_309_720)
    static let yesterday = now.addingTimeInterval(-25 * 3600)

    static let notes = UpdateNotes(ObservedString("Names two more agents.\nMends a gap in the day's chart."))
    static let offer = UpdateOffer(release: next, notes: notes)

    /// The same release, whose installation had begun in an earlier run.
    static let readyOffer = UpdateOffer(release: next, notes: notes, isReady: true)

    /// Why that release can't be installed on a Mac.
    static let obstacle = UpdateObstacle.needsNewerMacOS(from: UpdateMacOS("27.0"))

    /// The macOS that the made-up copies run on.
    static let macOS = system("26.4.0")

    /// The answer that the next release is out and can't be installed.
    static func outOfReach(
        _ obstacle: UpdateObstacle = UpdateFixtures.obstacle, date: Date = now, listed: UpdateRelease? = nil
    ) -> UpdateAnswer {
        UpdateAnswer(
            date: date, newest: running, beyond: UpdateOutOfReach(next, obstacle, running: running, on: macOS),
            listed: listed
        )
    }

    static func system(_ text: String) -> UpdateMacOS {
        UpdateMacOS(text)! // A test's own fixed text.
    }

    /// A clock of 24 hours in US English, as the copy guide writes times.
    static let formatter = SightFormatter(
        locale: Locale(identifier: "en_US@hours=h23"), calendar: Calendar(identifier: .gregorian), timeZone: .gmt
    )

    static func release(_ version: String, _ build: Int) -> UpdateRelease {
        UpdateRelease(version: version, build: String(build))! // A test's own fixed text.
    }

    /// A release that was downloaded and moved to Applications, unless told otherwise.
    static func setup(
        _ launch: UpdateSetup.Launch = .live, running: UpdateRelease = UpdateFixtures.running, hasAddress: Bool = true,
        isInApplications: Bool = true, macOS: UpdateMacOS = UpdateFixtures.macOS
    ) -> UpdateSetup {
        UpdateSetup(
            launch: launch, running: running, hasAddressAndKey: hasAddress, isInApplications: isInApplications,
            macOS: macOS
        )
    }

    static func model(
        _ setup: UpdateSetup = setup(), isTold: Bool = true, isAutomatic: Bool = true, answer: UpdateAnswer? = nil
    ) -> UpdateModel {
        UpdateModel(setup: setup, isTold: isTold, isAutomatic: isAutomatic, answer: answer)
    }

    /// A model that was launched and took these events, with every step it gave.
    static func run(
        _ events: [UpdateModel.Event], in start: UpdateModel = model()
    ) -> (model: UpdateModel, steps: [UpdateModel.Step]) {
        var model = start
        let steps = events.flatMap { model.handle($0) }
        return (model, steps)
    }

    /// Everything that can be pressed in the lines and the window of a model.
    static func offered(by model: UpdateModel) -> Set<UpdateAction> {
        let lines = [model.settingsRow(now: now, formatter: formatter), model.glanceLine]
            .compactMap { $0?.isEnabled == true ? $0?.action : nil }
        let menu = model.menuLine?.isEnabled == true ? [UpdateAction.update] : []
        let window = model.windowContent(now: now, formatter: formatter)?.actions ?? []
        return Set(lines + menu + window)
    }
}
