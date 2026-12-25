// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

/// What the update window and Glance draw of the model (docs/engineering/views.md §19.5, §19.6), as whole values. The
/// samples that the previews and the reference images draw are held to it, so a picture never says what the window
/// does not.
@Suite(.hangCeiling)
struct UpdatePageTests {
    private typealias Fixture = UpdateFixtures

    /// The offer with the notes of the picture.
    private static let offer = UpdateOffer(
        release: Fixture.next,
        notes: UpdateNotes(ObservedString("Names two more agents.\nFixes the meter's fourth row."))
    )

    /// How the window comes to say what each sample shows.
    private static let ways: [String: [UpdateModel.Event]] = {
        let asked: [UpdateModel.Event] = [.launched, .pressedUpdate]
        let offered = asked + [.found(offer, date: Fixture.now), .readOffer]
        let agreed = offered + [.agreed(mayReplace: true)]
        let longAgo = Fixture.now.addingTimeInterval(-48.1 * 3600)
        return [
            "checking": asked,
            "offered": offered,
            "downloading": agreed + [.progressed(.downloading(received: 3_000_000, expected: 12_000_000))],
            "unpacking": agreed + [.progressed(.unpacking)],
            "installing": agreed + [.progressed(.unpacking), .ready],
            "nothing-newer": asked + [.nothingNewer(date: Fixture.now)],
            "answered-long-ago": asked + [.nothingNewer(date: longAgo)],
            "out-of-reach": asked + [.outOfReach(Fixture.next, Fixture.obstacle, date: Fixture.now)],
            "list-not-signed": asked + [.failed(.listNotSigned)],
            "list-not-signed-with-newer": [
                .launched, .began, .found(offer, date: Fixture.yesterday), .ended, .pressedUpdate,
                .failed(.listNotSigned),
            ],
            "not-checked-out-of-reach": [
                .launched, .began, .outOfReach(Fixture.next, Fixture.obstacle, date: Fixture.yesterday), .ended,
                .pressedUpdate, .failed(.noAnswer),
            ],
            "not-installed": agreed + [.failed(.installFailed)],
            "account-may-not": offered + [.agreed(mayReplace: false)],
        ]
    }()

    private func page(_ events: [UpdateModel.Event]) -> UpdatePage<UpdateAction>? {
        Fixture.run(events).model.windowPage(now: Fixture.now, formatter: Fixture.formatter)
    }

    @Test func `each sample of the window is what the window draws`() throws {
        #expect(Set(Self.ways.keys) == Set(UpdateSamples.all.map(\.name)))
        for (name, sample) in UpdateSamples.all {
            let way = try #require(Self.ways[name])
            #expect(page(way)?.named == sample, "\(name)")
        }
    }

    /// The samples name a button's action by its title, so what a press does is held here.
    @Test func `each button does what its words say`() {
        let failed = page(Self.ways["not-installed"] ?? [])?.buttons
        #expect(failed?.main?.action == .tryAgain)
        #expect(failed?.others.map(\.action) == [.openDownloadPage])
        #expect(failed?.closing?.action == .close)
        let offered = page(Self.ways["offered"] ?? [])?.buttons
        #expect(offered?.main?.action == .updateAndReopen && offered?.closing?.action == .notNow)
        #expect(page(Self.ways["checking"] ?? [])?.buttons.closing?.action == .cancel)
    }

    /// An offer that just came is drawn as it will be, and only Return waits.
    @Test func `an offer that can't have been read yet is the same page with Return waiting`() throws {
        let read = try #require(page(Self.ways["offered"] ?? []))
        let new = try #require(page((Self.ways["offered"] ?? []) + [.sawOffer]))
        #expect(read.buttons.isMainArmed && !new.buttons.isMainArmed)
        let waiting = UpdatePage<UpdateAction>.Buttons(
            main: read.buttons.main, isMainArmed: false, closing: read.buttons.closing
        )
        #expect(new == UpdatePage(
            headline: read.headline, detail: read.detail, notes: read.notes, explanation: read.explanation,
            buttons: waiting
        ))
    }

    /// The window can only draw one button that ends it, so no list of buttons may have two.
    @Test func `no page loses a button`() {
        for events in Self.ways.values {
            let model = Fixture.run(events).model
            let content = model.windowContent(now: Fixture.now, formatter: Fixture.formatter)
            let buttons = model.windowPage(now: Fixture.now, formatter: Fixture.formatter)?.buttons
            let drawn = [buttons?.main].compactMap(\.self) + (buttons?.others ?? [])
                + [buttons?.closing].compactMap(\.self)
            #expect(drawn.map(\.action) == content?.actions)
        }
    }

    @Test func `a closed window draws nothing`() {
        #expect(page([.launched]) == nil)
    }

    // MARK: - Settings

    private func card(_ model: UpdateModel) -> UpdateSettings {
        model.updateSettings(now: Fixture.now, formatter: Fixture.formatter)
    }

    /// The day the frame draws: a check an hour ago that found nothing newer.
    @Test func `the samples of the card in Settings are what it draws`() {
        let upToDate = UpdateAnswer(date: Fixture.now.addingTimeInterval(-3600), newest: Fixture.running)
        #expect(card(Fixture.model(answer: upToDate)) == UpdateSamples.settings)
        #expect(card(Fixture.model(Fixture.setup(.demo), answer: upToDate)) == UpdateSamples.settingsInDemoMode)
        #expect(card(Fixture.model(answer: UpdateAnswer(date: Fixture.yesterday, newest: Fixture.next)))
            == UpdateSamples.settingsWithNewer)
        let failed = Fixture.run(
            [.launched, .began, .failed(.listNotSigned), .ended],
            in: Fixture.model(answer: UpdateAnswer(date: Fixture.yesterday, newest: Fixture.next))
        )
        #expect(card(failed.model) == UpdateSamples.settingsNotSigned)
        #expect(card(Fixture.model(Fixture.setup(hasAddress: false))) == UpdateSamples.settingsFromSource)
    }

    @Test func `the switch stands as it was turned`() {
        for isAutomatic in [true, false] {
            #expect(card(Fixture.model(isAutomatic: isAutomatic)).automatic?.isOn == isAutomatic)
        }
    }

    // MARK: - Glance

    @Test func `the sample of Glance's line is what Glance draws`() {
        let known = Fixture.model(answer: UpdateAnswer(date: Fixture.yesterday, newest: Fixture.next))
        #expect(known.glanceUpdate == UpdateSamples.glance)
        #expect(Fixture.model().glanceUpdate == nil)
    }

    /// Glance shows no control that does nothing.
    @Test func `in demo mode Glance's line has no button`() {
        let demo = Fixture.model(
            Fixture.setup(.demo), answer: UpdateAnswer(date: Fixture.yesterday, newest: Fixture.next)
        )
        #expect(demo.glanceUpdate == GlanceUpdate(text: UpdateSamples.glance.text, button: nil))
    }
}

private extension UpdatePage where Action == UpdateAction {
    /// The page with the title of each button in the place of its action, as the samples have it.
    var named: UpdateSamples.Page {
        func named(_ button: Button) -> UpdateSamples.Page.Button {
            UpdateSamples.Page.Button(title: button.title, action: button.title)
        }
        return UpdateSamples.Page(
            headline: headline,
            detail: detail,
            notes: notes.map {
                UpdateSamples.Page.Notes(heading: $0.heading, spokenName: $0.spokenName, lines: $0.lines)
            },
            explanation: explanation,
            share: share,
            buttons: UpdateSamples.Page.Buttons(
                main: buttons.main.map(named), isMainArmed: buttons.isMainArmed, others: buttons.others.map(named),
                closing: buttons.closing.map(named)
            )
        )
    }
}
