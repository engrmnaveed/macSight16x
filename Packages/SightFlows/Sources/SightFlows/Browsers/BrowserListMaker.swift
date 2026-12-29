// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightActorsSessions
import SightCore

/// Makes the list of browsers for this Mac, in the three ways of `../decisions.md` #175 and no other: Sight's own list,
/// the person's default browser, and the apps they added (docs/engineering/store.md §19).
///
/// It clears nothing and tells nobody. Whoever asks hands the list to the pipeline, and the store then clears by it.
///
/// **It gives a list only where it knows every app that belongs on it.** Where the person's own apps cannot be read, or
/// a new default browser cannot be saved, it throws, and nothing that connects is to be stored until it does not. A
/// list without them would be taken at its word: those apps' places would be stored, and nobody would be told.
public struct BrowserListMaker: Sendable {
    private let shipped: ShippedLists
    private let persons: any PersonsBrowserKeeper
    private let apps: any InstalledApps

    /// Makes one. It reads nothing until it is asked for a list.
    public init(shipped: ShippedLists, persons: any PersonsBrowserKeeper, apps: any InstalledApps) {
        self.shipped = shipped
        self.persons = persons
        self.apps = apps
    }

    /// Makes the list as things are now.
    ///
    /// The default browser is saved as soon as it is seen and not only once another is: Sight may be off when that
    /// happens, and would then never have known. One of Sight's own is on the list anyway and is not saved.
    public func make() async throws(PersonsBrowserRefusal) -> MadeBrowserList {
        // First, so that nothing is looked for where there can be no list.
        var kept = try await persons.browsers()
        let earlier = Set(kept.map(\.id))
        let usedBefore = try await persons.ownListUsed()

        var current: PersonsBrowserID?
        var own: [BrowserApp] = []
        if let found = await apps.defaultBrowser() {
            if let app = ownBrowser(found) {
                own.append(app)
            } else if let app = BrowserApp(found) {
                let saved = try await persons.keep(app, as: .defaultBrowser)
                current = saved.id
                kept.removeAll { $0.id == saved.id }
                kept.append(saved)
                kept.sort { $0.id.rawValue < $1.id.rawValue }
            }
        }
        for program in ownPrograms {
            own += await apps.copies(of: program.signingIdentifier).compactMap(ownBrowser)
        }
        let list = await BrowserList(
            own: own,
            defaultBrowser: withCopies(kept.filter { $0.id == current }.map(\.app)),
            added: withCopies(kept.filter { $0.id != current }.map(\.app)),
            signaturesOf: shipped.pair
        )
        if usedBefore != shipped.browsers.sequence {
            try await persons.noteOwnList(shipped.browsers.sequence)
        }
        return await MadeBrowserList(
            pair: shipped.pair,
            list: list,
            entries: shipped.browsers.entries,
            apps: shown(kept, current: current, earlier: earlier)
        )
    }

    // MARK: - Sight's own

    /// The app's own program of each browser on Sight's list. Its helpers are listed too and are no app to look for.
    private var ownPrograms: [BrowserProgram] {
        shipped.browsers.entries.filter { $0.kind == .browser }.compactMap(\.programs.first)
    }

    /// An app that was found, if it is one of Sight's own by the listed signature, and only then. By its identifier
    /// alone any app could be, since each writes its own.
    private func ownBrowser(_ found: InstalledApp) -> BrowserApp? {
        guard let app = BrowserApp(found) else { return nil }
        return isOwn(app) || isMacOSsOwn(found, app) ? app : nil
    }

    /// Whether an app has the signature of a listed browser that a team signs.
    private func isOwn(_ app: BrowserApp) -> Bool {
        ownPrograms.contains { program in
            guard let team = program.team?.untrusted else { return false }
            return app.signature?.isOf(team: team, program.signingIdentifier.untrusted) ?? false
        }
    }

    /// Whether an app is a listed browser that is part of macOS. Such a one has no team, and so no signature that is
    /// kept (`BrowserApp`).
    ///
    /// It has to be where only macOS can put it. The check of its signature does not show that nothing was added to a
    /// copy of it (`LiveAppReader`), and anyone can make one.
    private func isMacOSsOwn(_ found: InstalledApp, _ app: BrowserApp) -> Bool {
        let place = app.place.untrusted
        guard let signing = found.signing, signing.isPartOfMacOS, app.holds(found.program),
              place.hasPrefix("/System/"), !place.hasPrefix("/System/Volumes/Data/")
        else { return false }
        return ownPrograms.contains { program in
            program.team == nil && BrowserRule.isSameText(signing.signingIdentifier, program.signingIdentifier)
        }
    }

    // MARK: - The person's

    /// Each app at the place it is kept with, and beside it every copy that macOS knows of and that has its signature.
    /// So an app that was moved is on the list with all its helpers, whose own signatures nobody has read. The copies
    /// are not saved: they are on the list for as long as the app is, and leave it with the app.
    private func withCopies(_ kept: [BrowserApp]) async -> [BrowserApp] {
        var found = kept
        for app in kept {
            guard let signature = app.signature, let team = signature.teamIdentifier else { continue }
            found += await apps.copies(of: ObservedString(signature.signingIdentifier)).compactMap(BrowserApp.init)
                .filter { $0.signature?.isOf(team: team, signature.signingIdentifier) ?? false }
        }
        return found
    }

    /// The person's apps for the page. One that Sight's own list has too is there as Sight's own.
    private func shown(
        _ kept: [PersonsBrowser],
        current: PersonsBrowserID?,
        earlier: Set<PersonsBrowserID>
    ) async -> [MadeBrowserList.App] {
        var shown: [MadeBrowserList.App] = []
        for browser in kept where !isOwn(browser.app) {
            let earlierReason: MadeBrowserList.Reason = browser.ground == .added ? .added : .wasDefault
            let isThere = await apps.isThere(browser.app.place)
            shown.append(MadeBrowserList.App(
                id: browser.id,
                app: browser.app,
                reason: browser.id == current ? .isDefault : earlierReason,
                isMissing: !isThere,
                isNew: !earlier.contains(browser.id)
            ))
        }
        return shown
    }
}

private extension BrowserSignature {
    /// Whether it is this team's, under this identifier. Both are ASCII wherever they were let in.
    func isOf(team: String, _ identifier: String) -> Bool {
        teamIdentifier == team && signingIdentifier == identifier
    }
}
