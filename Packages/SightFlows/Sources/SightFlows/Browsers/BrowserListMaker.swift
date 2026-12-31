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
/// **It has every copy that macOS knows of and that is not shown to be somebody else's app.** One in the middle of an
/// update, or one that can't be read, has its place too. All that such a place gives is cover for programs of the
/// signer that is listed for the browser, or that the person's is kept with, and for those there that can't be read.
/// A check cut short by the limit at a kept place or at the default browser leaves that whole place covered.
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
        // Asked for before the copies are looked for, since there may be no list for it, and judged after: one that
        // can't be read is known as Sight's own only by its place among theirs.
        let named = try await namedDefaultBrowser(besides: before)
        var limited = named?.found.checkWasLimited == true
        var own = await ownCopies(limited: &limited)
        var current: PersonsBrowser?
        if let named {
            if let place = ownPlace(ofDefault: named.found, named.app, among: own) {
                own.append(place)
                // The person may have chosen another team's build under this identifier. Until a check can
                // tell, cover the whole place as well, without saving a second entry for a listed browser.
                if named.found.checkWasLimited {
                    own.append(BrowserPlace(named.app))
                }
            } else {
                // The last step that can fail. Were there one after it, the default browser would be saved and no list
                // given, and the next list would not call it new.
                current = try await saved(named.app)
            }
        }
        let currents = [current].compactMap(\.self)
        var others = before.filter { $0.id != current?.id }
        var now = await currentApps(of: others)
        others = await taught(others, by: now)
        let kept = (others + currents).sorted { $0.id.rawValue < $1.id.rawValue }
        if let current {
            now[current.id] = named?.found
        }
        let builds = Self.otherBuilds(among: kept, now: now)
        let defaults = await everyPlace(of: currents, now: now, limited: &limited)
        let added = await everyPlace(of: others, now: now, limited: &limited)
        return MadeBrowserList(
            pair: shipped.pair,
            list: BrowserList(
                own: own,
                defaultBrowser: defaults + currents.compactMap { builds[$0.id] },
                added: added,
                addedNow: others.compactMap { builds[$0.id].map { BrowserPlace($0) } },
                signaturesOf: shipped.pair
            ),
            entries: shipped.browsers.entries,
            apps: shown(kept, current: current?.id, earlier: Set(before.map(\.id)), now: now),
            earlierOwnList: earlierOwnList,
            hadLimitedCheck: limited || now.values.contains(where: \.checkWasLimited)
        )
    }

    /// Notes that this list of Sight's own is the one in use. For whoever was given one with an `earlierOwnList`, once
    /// the store has cleared by it, and not before: a quit in between would leave a later list that looks used though
    /// nothing was cleared by it.
    public func noteOwnListUsed() async throws(PersonsBrowserRefusal) {
        try await persons.noteOwnList(shipped.browsers.sequence)
    }

    /// The number of the list of Sight's own that was used last, if this one is a later one. Otherwise nobody has to
    /// wait for a clearing to note it: it is the first, the same, or an older Sight's. Then the number is noted here.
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

    /// Where each copy of a browser on Sight's list is, with the signer that is listed for it.
    private func ownCopies(limited: inout Bool) async -> [BrowserPlace] {
        var copies: [BrowserPlace] = []
        for program in ownPrograms {
            for copy in await apps.copies(of: program.signingIdentifier) {
                guard let place = ownPlace(of: copy, as: program) else { continue }
                limited = limited || copy.checkWasLimited
                copies.append(place)
            }
        }
        return copies
    }

    /// Whether an app that macOS found under a browser's identifier, or at its place, may be that browser. It is not
    /// where it is shown to be another one: its own program was read and has another signature, or one that anybody can
    /// write, or is not in the app. Any app can use any identifier.
    ///
    /// One whose signature could not be read may be, as one of its programs would be covered there.
    private static func mayBe(_ signature: BrowserSignature, _ found: InstalledApp, _ app: BrowserApp) -> Bool {
        guard let signing = found.signing else { return true }
        return app.holds(found.program) && BrowserRule.isAmong([signature], signing)
    }

    /// Where an app is that macOS found under a listed browser's identifier, if it may be that one.
    private func ownPlace(of found: InstalledApp, as program: BrowserProgram) -> BrowserPlace? {
        let team = program.team?.untrusted
        let listed = BrowserSignature(
            teamIdentifier: team, signingIdentifier: program.signingIdentifier.untrusted, programName: nil
        )
        guard let app = BrowserApp(found), Self.mayBe(listed, found, app) else { return nil }
        guard let team else {
            return Self.isPutThereByMacOS(app) ? BrowserPlace(app, signer: .macOS) : nil
        }
        return BrowserPlace(app, signer: .team(team))
    }

    /// Whether an app is where only macOS can put one. A listed browser that is part of macOS has no team, and macOS
    /// signs a great many programs: a copy of it somewhere else would cover every one of them that is put into it.
    private static func isPutThereByMacOS(_ app: BrowserApp) -> Bool {
        let place = app.place.untrusted
        return place.hasPrefix("/System/") && !place.hasPrefix("/System/Volumes/Data/")
    }

    /// The default browser's place, if it is one of Sight's own: by the signature of its program, or where that could
    /// not be read, because one of their copies is there.
    private func ownPlace(
        ofDefault found: InstalledApp,
        _ app: BrowserApp,
        among copies: [BrowserPlace]
    ) -> BrowserPlace? {
        guard found.signing == nil else {
            return ownPrograms.lazy.compactMap { ownPlace(of: found, as: $0) }.first
        }
        return copies.first { $0.path.elementsEqual(app.place.untrusted.utf8) }
    }

    /// Whether an app that is kept is one of Sight's own, by the signature it is kept with.
    private func isOwn(_ app: BrowserApp) -> Bool {
        ownPrograms.contains { program in
            guard let team = program.team?.untrusted else { return false }
            return app.signature?.isOf(team: team, program.signingIdentifier.untrusted) ?? false
        }
    }

    // MARK: - The person's

    /// The app that macOS names as the default browser, as it was found and as it would be kept, or `nil` where macOS
    /// names none, or one that was deleted and whose place is on the list already.
    ///
    /// Of one that is gone from any other place there is no list, as nobody knows which browser it was: one that was
    /// moved may be running somewhere else.
    private func namedDefaultBrowser(
        besides kept: [PersonsBrowser]
    ) async throws(NoBrowserList) -> (found: InstalledApp, app: BrowserApp)? {
        switch await apps.defaultBrowser() {
        case .notNamed:
            return nil
        case let .gone(place):
            guard kept.contains(where: { BrowserRule.isSameText($0.app.place, place) }) else {
                throw .defaultBrowserIsNotOneApp
            }
            return nil
        case .notOneApp:
            throw .defaultBrowserIsNotOneApp
        case let .app(found):
            // Its place may name no bundle, such as `/` itself. That is no app either.
            guard let app = BrowserApp(found) else { throw .defaultBrowserIsNotOneApp }
            return (found, app)
        }
    }

    private func saved(_ app: BrowserApp) async throws(NoBrowserList) -> PersonsBrowser {
        do {
            return try await persons.keep(app, as: .defaultBrowser)
        } catch {
            throw .persons(error)
        }
    }

    /// The app that is now where each was kept, or where a link there leads, for those that still are somewhere.
    private func currentApps(of kept: [PersonsBrowser]) async -> [PersonsBrowserID: InstalledApp] {
        var found: [PersonsBrowserID: InstalledApp] = [:]
        for browser in kept {
            found[browser.id] = await apps.currentApp(at: browser.app.place)
        }
        return found
    }

    /// The apps as they are kept, where one that has no signature learns that of the app that is at its place now, if
    /// that one's was checked. It has to be at that very place and not where a link leads, which may be somebody else's
    /// app. One can have come to the list while it was being updated or could not be read. Until it learns who signs
    /// there, whatever is there, or was started by it, is taken for the browser's.
    ///
    /// The list is made though that could not be saved. The place then goes on covering everything until the next one.
    private func taught(
        _ kept: [PersonsBrowser],
        by now: [PersonsBrowserID: InstalledApp]
    ) async -> [PersonsBrowser] {
        var taught = kept
        for (index, browser) in kept.enumerated() where browser.app.signature == nil {
            guard let app = now[browser.id].flatMap({ BrowserApp($0) }), app.signature != nil,
                  BrowserRule.isSameText(app.place, browser.app.place)
            else { continue }
            if let learned = try? await persons.learn(app, for: browser.id) {
                taught[index] = learned
            }
        }
        return taught
    }

    /// Each app at every place it is known to have, so that its helpers are covered, whose identifiers nobody has read:
    /// the place it is kept with; where that leads now, since a program that runs there is found under that path and no
    /// other; and that of every copy that macOS knows of, unless it is shown to be somebody else's app.
    ///
    /// Each has the signature that the app is kept with, also where a link leads: whoever put the link there may have
    /// led it to somebody else's app. Only the first is saved. The others are on the list for as long as the app is,
    /// and leave it with the app.
    private func everyPlace(
        of kept: [PersonsBrowser],
        now: [PersonsBrowserID: InstalledApp],
        limited: inout Bool
    ) async -> [BrowserApp] {
        var found = kept.map(\.app)
        found += kept.compactMap { browser in now[browser.id].flatMap { browser.app.moved(to: $0.place) } }
        for app in kept.map(\.app) {
            guard let signature = app.signature, signature.teamIdentifier != nil else { continue }
            for copy in await apps.copies(of: ObservedString(signature.signingIdentifier)) {
                guard let there = BrowserApp(copy), Self.mayBe(signature, copy, there),
                      let moved = app.moved(to: there.place) else { continue }
                limited = limited || copy.checkWasLimited
                found.append(moved)
            }
        }
        return found
    }

    /// The app that is there today, for each whose place is still its own and no link, where it is shown to be another
    /// one than every app that is kept at that place: another build, which another team signs, or none. Its programs
    /// are the person's browser all the same, and by the signers that are kept they would be somebody else's.
    ///
    /// One that may still be a kept app is left out, and that is also one that isn't valid today or can't be read. The
    /// place has its signer already. Where the check ran out of time or room, today's build could have another
    /// signer. Cover every program there for this list, alongside the signer the person kept.
    private static func otherBuilds(
        among kept: [PersonsBrowser],
        now: [PersonsBrowserID: InstalledApp]
    ) -> [PersonsBrowserID: BrowserApp] {
        var builds: [PersonsBrowserID: BrowserApp] = [:]
        for browser in kept {
            guard let found = now[browser.id], let app = BrowserApp(found),
                  BrowserRule.isSameText(app.place, browser.app.place)
            else { continue }
            let mayBeKept = kept.contains { one in
                BrowserRule.isSameText(one.app.place, app.place)
                    && one.app.signature.map { mayBe($0, found, app) } ?? false
            }
            builds[browser.id] = mayBeKept && !found.checkWasLimited ? nil : app
        }
        return builds
    }

    /// The person's apps for the page. One that Sight's own list has too is there as Sight's own.
    private func shown(
        _ kept: [PersonsBrowser],
        current: PersonsBrowserID?,
        earlier: Set<PersonsBrowserID>,
        now: [PersonsBrowserID: InstalledApp]
    ) -> [MadeBrowserList.App] {
        kept.filter { !isOwn($0.app) }.map { browser in
            let earlierReason: MadeBrowserList.Reason = browser.ground == .added ? .added : .wasDefault
            return MadeBrowserList.App(
                id: browser.id,
                app: browser.app,
                reason: browser.id == current ? .isDefault : earlierReason,
                isMissing: now[browser.id] == nil,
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
