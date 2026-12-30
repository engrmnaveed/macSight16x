// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
import SightFlows
import Synchronization

/// The apps of a Mac that a test made up. Nothing asks this Mac which apps it has.
final class MadeApps: InstalledApps {
    struct State {
        var installed: [InstalledApp] = []
        var defaultBrowser = DefaultBrowser.notNamed
        /// Where a link leads that stands at a place, or above it.
        var links: [ObservedString: ObservedString] = [:]
        /// The identifier that an app writes of itself, by its place, where its signature cannot be read.
        var claims: [ObservedString: ObservedString] = [:]
        /// Which identifiers were asked for.
        var asked: Set<String> = []
        /// How often macOS was asked for the default browser.
        var askedForDefault = 0
    }

    let state = Mutex(State())

    func defaultBrowser() async -> DefaultBrowser {
        state.withLock { state in
            state.askedForDefault += 1
            return state.defaultBrowser
        }
    }

    /// Whatever claims the identifier, as macOS answers: by what an app writes of itself, whoever signed it.
    func copies(of identifier: ObservedString) async -> [InstalledApp] {
        state.withLock { state in
            state.asked.insert(identifier.untrusted)
            return state.installed.filter { ($0.signing?.signingIdentifier ?? state.claims[$0.place]) == identifier }
        }
    }

    func currentApp(at place: ObservedString) async -> InstalledApp? {
        state.withLock { state in
            let now = state.links[place] ?? place
            return state.installed.first { $0.place == now }
        }
    }

    func install(_ apps: InstalledApp...) {
        state.withLock { $0.installed += apps }
    }

    /// Installs an app whose signature cannot be read, and that says of itself that it has an identifier.
    func install(unread app: InstalledApp, claiming identifier: String) {
        state.withLock { state in
            state.installed.append(InstalledApp(place: app.place, name: app.name, program: app.program, signing: nil))
            state.claims[app.place] = ObservedString(identifier)
        }
    }

    /// Leaves a link where an app was, to where another is.
    func link(_ app: InstalledApp, to now: InstalledApp) {
        state.withLock { $0.links[app.place] = now.place }
    }

    func remove(_ app: InstalledApp) {
        state.withLock { $0.installed.removeAll { $0 == app } }
    }

    func setDefault(_ app: InstalledApp?) {
        state.withLock { $0.defaultBrowser = app.map(DefaultBrowser.app) ?? .notNamed }
    }

    /// An app called "Example …" in a folder, signed by a team under an identifier, or by nobody Sight can tell.
    static func app(
        _ name: String,
        _ identifier: String?,
        team: String? = "EXAMPLETM1",
        in folder: String = "/Applications",
        isAdHoc: Bool = false,
        validity: SignatureValidity = .anchoredToApple
    ) -> InstalledApp {
        let place = "\(folder)/Example \(name).app"
        return InstalledApp(
            place: ObservedString(place),
            name: ObservedString("Example \(name)"),
            program: ObservedString("\(place)/Contents/MacOS/Example \(name)"),
            signing: identifier.map { identifier in
                SigningIdentity(
                    signingIdentifier: ObservedString(identifier),
                    teamIdentifier: team.map { ObservedString($0) },
                    isPlatformBinary: team == nil,
                    isAdHoc: isAdHoc,
                    validity: isAdHoc ? .validWithoutAppleAnchor : validity
                )
            }
        )
    }
}

/// The table of the person's browsers in memory, by the rules of the store's own.
final class MadeKeeper: PersonsBrowserKeeper {
    struct State {
        var browsers: [PersonsBrowser] = []
        var ownListUsed: Int?
        var notes = 0
        /// What each call throws, by its name.
        var refusing: [String: PersonsBrowserRefusal] = [:]
    }

    let state = Mutex(State())

    init(_ apps: [(InstalledApp, PersonsBrowser.Ground)] = []) {
        for (app, ground) in apps {
            state.withLock { Self.keep(app, ground, in: &$0) }
        }
    }

    func browsers() async throws(PersonsBrowserRefusal) -> [PersonsBrowser] {
        try refuse("browsers")
        return state.withLock(\.browsers)
    }

    func keep(
        _ app: BrowserApp,
        as ground: PersonsBrowser.Ground
    ) async throws(PersonsBrowserRefusal) -> PersonsBrowser {
        try refuse("keep")
        return state.withLock { Self.keep(app, ground, in: &$0) }
    }

    /// The app without a signature, and no other, and none that is not there any more. It keeps its name.
    func learn(_ app: BrowserApp, for id: PersonsBrowserID) async throws(PersonsBrowserRefusal) -> PersonsBrowser? {
        try refuse("learn")
        return state.withLock { state in
            let there = state.browsers.filter { $0.app.place == app.place }
            guard let signature = app.signature, let row = there.first(where: { $0.id == id }),
                  row.app.signature == nil,
                  !there.contains(where: { $0.app.signature.map(Self.signer) == Self.signer(signature) })
            else { return nil }
            let taught = BrowserApp(
                storedPlace: row.app.place.untrusted, name: row.app.name, signature: signature
            )
            return taught.map { Self.keep($0, row.ground, in: &state) }
        }
    }

    func ownListUsed() async throws(PersonsBrowserRefusal) -> Int? {
        try refuse("ownListUsed")
        return state.withLock(\.ownListUsed)
    }

    func noteOwnList(_ sequence: Int) async throws(PersonsBrowserRefusal) {
        try refuse("noteOwnList")
        state.withLock {
            $0.ownListUsed = sequence
            $0.notes += 1
        }
    }

    private func refuse(_ call: String) throws(PersonsBrowserRefusal) {
        if let refusal = state.withLock({ $0.refusing[call] }) {
            throw refusal
        }
    }

    /// What one signature is told from another by.
    private static func signer(_ signature: BrowserSignature) -> [String?] {
        [signature.teamIdentifier, signature.signingIdentifier]
    }

    private static func keep(_ app: InstalledApp, _ ground: PersonsBrowser.Ground, in state: inout State) {
        if let app = BrowserApp(app) {
            _ = keep(app, ground, in: &state)
        }
    }

    /// Of the apps at its place the one with its signature, or else the one with none, is this app under what it is
    /// called now. One that has no signature now is the first there, which stays as it was where it has one.
    private static func keep(
        _ app: BrowserApp, _ ground: PersonsBrowser.Ground, in state: inout State
    ) -> PersonsBrowser {
        let there = state.browsers.indices.filter { state.browsers[$0].app.place == app.place }
        let signed = there.first { state.browsers[$0].app.signature.map(signer) == app.signature.map(signer) }
        let known = app.signature == nil
            ? there.first
            : signed ?? there.first { state.browsers[$0].app.signature == nil }
        if let known {
            let row = state.browsers[known]
            if app.signature != nil || row.app.signature == nil {
                state.browsers[known] = PersonsBrowser(id: row.id, app: app, ground: row.ground, since: row.since)
            }
            return state.browsers[known]
        }
        let number = Int64(state.browsers.count + 1)
        let kept = PersonsBrowser(
            id: PersonsBrowserID(rawValue: number), app: app, ground: ground, since: Date(timeIntervalSince1970: 0)
        )
        state.browsers.append(kept)
        return kept
    }
}
