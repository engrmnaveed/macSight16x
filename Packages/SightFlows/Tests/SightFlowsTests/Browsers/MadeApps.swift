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
        var defaultBrowser: InstalledApp?
        /// Which identifiers were asked for.
        var asked: Set<String> = []
    }

    let state = Mutex(State())

    func defaultBrowser() async -> InstalledApp? {
        state.withLock(\.defaultBrowser)
    }

    /// Whatever claims the identifier, as macOS answers: by what an app writes of itself, whoever signed it.
    func copies(of identifier: ObservedString) async -> [InstalledApp] {
        state.withLock { state in
            state.asked.insert(identifier.untrusted)
            return state.installed.filter { $0.signing?.signingIdentifier == identifier }
        }
    }

    func isThere(_ place: ObservedString) async -> Bool {
        state.withLock { $0.installed.contains { $0.place == place } }
    }

    func install(_ apps: InstalledApp...) {
        state.withLock { $0.installed += apps }
    }

    func remove(_ app: InstalledApp) {
        state.withLock { $0.installed.removeAll { $0 == app } }
    }

    func setDefault(_ app: InstalledApp?) {
        state.withLock { $0.defaultBrowser = app }
    }

    /// An app called "Example …" in a folder, signed by a team under an identifier, or by nobody Sight can tell.
    static func app(
        _ name: String,
        _ identifier: String?,
        team: String? = "EXAMPLETM1",
        in folder: String = "/Applications",
        isAdHoc: Bool = false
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
                    validity: isAdHoc ? .validWithoutAppleAnchor : .anchoredToApple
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

    private static func keep(_ app: InstalledApp, _ ground: PersonsBrowser.Ground, in state: inout State) {
        if let app = BrowserApp(app) {
            _ = keep(app, ground, in: &state)
        }
    }

    private static func keep(
        _ app: BrowserApp, _ ground: PersonsBrowser.Ground, in state: inout State
    ) -> PersonsBrowser {
        if let known = state.browsers.first(where: { $0.app == app }) {
            return known
        }
        let number = Int64(state.browsers.count + 1)
        let kept = PersonsBrowser(
            id: PersonsBrowserID(rawValue: number), app: app, ground: ground, since: Date(timeIntervalSince1970: 0)
        )
        state.browsers.append(kept)
        return kept
    }
}
