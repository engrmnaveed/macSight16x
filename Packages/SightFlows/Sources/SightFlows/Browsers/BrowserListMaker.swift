// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightActorsSessions
import SightCore

/// Makes the list of browsers for this Mac, in the three ways of `../decisions.md` #175 and no other: Sight's own list,
/// the person's default browser, and the apps they added (docs/engineering/store.md §19).
///
/// It clears nothing and tells nobody. Whoever asks hands the list to the pipeline, and the store then clears by it.
///
/// **It gives no list that lacks one of the person's own apps.** Where those cannot be read, or a new default browser
/// cannot be saved or has no place that is its own, it throws, and nothing that connects is to be stored until it does
/// not. A list without them would be taken at its word: those apps' places would be stored, and nobody would be told.
///
/// **Of Sight's own it can lack the place of one, and does not say so.** A copy whose signature did not pass, or could
/// not be read, is left off as one that only claims to be that browser is. Then those of its programs that the own list
/// names are known by their signatures, and where its other programs connect is stored. Any app can claim to be one, so
/// a list that was refused for such a copy would let it stop Sight's record.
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
    public func make() async throws(NoBrowserList) -> MadeBrowserList {
        // First, so that nothing is looked for where there can be no list.
        let before: [PersonsBrowser]
        let earlierOwnList: Int?
        do {
            before = try await persons.browsers()
            earlierOwnList = try await numberUsedBeforeThis()
        } catch {
            throw .persons(error)
        }
        // The last step that can fail. Were there one after it, the default browser would be saved and no list given,
        // and the next list would not call it new.
        let (ownDefault, current) = try await defaultBrowser()
        var own = ownDefault
        for program in ownPrograms {
            own += await apps.copies(of: program.signingIdentifier).compactMap(ownBrowser)
        }
        let others = before.filter { $0.id != current?.id }
        let kept = (others + [current].compactMap(\.self)).sorted { $0.id.rawValue < $1.id.rawValue }
        let places = await currentPlaces(of: kept)
        return await MadeBrowserList(
            pair: shipped.pair,
            list: BrowserList(
                own: own,
                defaultBrowser: everyPlace(of: [current].compactMap(\.self), now: places),
                added: everyPlace(of: others, now: places),
                signaturesOf: shipped.pair
            ),
            entries: shipped.browsers.entries,
            apps: shown(kept, current: current?.id, earlier: Set(before.map(\.id)), now: places),
            earlierOwnList: earlierOwnList
        )
    }

    /// Notes that this list of Sight's own is the one in use. For whoever was given one with an `earlierOwnList`, once
    /// the store has cleared by it, and not before: a quit in between would leave a longer list that looks as if the
    /// person had been shown it.
    public func noteOwnListUsed() async throws(PersonsBrowserRefusal) {
        try await persons.noteOwnList(shipped.browsers.sequence)
    }

    /// The number of the list of Sight's own that was used last, if this one is a later one. Otherwise there is nothing
    /// to show anyone: it is the first, or the same, or an older Sight's. Then the number is noted here.
    private func numberUsedBeforeThis() async throws(PersonsBrowserRefusal) -> Int? {
        let used = try await persons.ownListUsed()
        if let used, used < shipped.browsers.sequence {
            return used
        }
        if used != shipped.browsers.sequence {
            try await noteOwnListUsed()
        }
        return nil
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

    /// The default browser: as one of Sight's own, or saved as the person's, or neither where macOS names none.
    private func defaultBrowser() async throws(NoBrowserList) -> (own: [BrowserApp], persons: PersonsBrowser?) {
        switch await apps.defaultBrowser() {
        case .notNamed:
            return ([], nil)
        case .notOneApp:
            throw .defaultBrowserIsNotOneApp
        case let .app(found):
            if let app = ownBrowser(found) {
                return ([app], nil)
            }
            // Its place may name no bundle, such as `/` itself. That is no app either.
            guard let app = BrowserApp(found) else { throw .defaultBrowserIsNotOneApp }
            do {
                return try await ([], persons.keep(app, as: .defaultBrowser))
            } catch {
                throw .persons(error)
            }
        }
    }

    /// Where each app is now, for those that still are somewhere.
    private func currentPlaces(of kept: [PersonsBrowser]) async -> [PersonsBrowserID: ObservedString] {
        var places: [PersonsBrowserID: ObservedString] = [:]
        for browser in kept {
            places[browser.id] = await apps.currentPlace(of: browser.app.place)
        }
        return places
    }

    /// Each app at every place it is known to have, so that all its helpers are on the list, whose own signatures
    /// nobody has read: the place it is kept with; where that leads now, since a program that runs there is found under
    /// that path and no other; and that of every copy that macOS knows of and that has its signature.
    ///
    /// Only the first is saved. The others are on the list for as long as the app is, and leave it with the app.
    private func everyPlace(
        of kept: [PersonsBrowser],
        now places: [PersonsBrowserID: ObservedString]
    ) async -> [BrowserApp] {
        var found = kept.map(\.app)
        found += kept.compactMap { browser in
            places[browser.id].flatMap { place in
                BrowserApp(place: place, name: browser.app.name, program: place, signing: nil)
            }
        }
        for app in kept.map(\.app) {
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
        earlier: Set<PersonsBrowserID>,
        now places: [PersonsBrowserID: ObservedString]
    ) -> [MadeBrowserList.App] {
        kept.filter { !isOwn($0.app) }.map { browser in
            let earlierReason: MadeBrowserList.Reason = browser.ground == .added ? .added : .wasDefault
            return MadeBrowserList.App(
                id: browser.id,
                app: browser.app,
                reason: browser.id == current ? .isDefault : earlierReason,
                isMissing: places[browser.id] == nil,
                isNew: !earlier.contains(browser.id)
            )
        }
    }
}

private extension BrowserSignature {
    /// Whether it is this team's, under this identifier. Both are ASCII wherever they were let in.
    func isOf(team: String, _ identifier: String) -> Bool {
        teamIdentifier == team && signingIdentifier == identifier
    }
}
