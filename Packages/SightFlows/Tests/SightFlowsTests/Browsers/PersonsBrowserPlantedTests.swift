// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightActorsSessions
import SightCore
@testable import SightFlows
import Testing

/// A program that somebody else signed, put into the person's own browser or started by it from elsewhere: from the
/// list that is made to what is stored (store.md §19.1). Nobody hides a program that way, whatever putting it there did
/// to the browser.
struct PersonsBrowserPlantedTests {
    enum Standing: CaseIterable {
        case isDefault, wasDefault, added
    }

    /// What the browser is today, by the check of the app on the disk. It was kept signed by the first team.
    enum Today: CaseIterable {
        case untouched
        /// A file was added to it, as by whoever puts a program there, or it is being updated.
        case notValid
        case unread
        /// Another build, which no team signed.
        case signedAdHoc

        func app(team: String = "EXAMPLETM1") -> InstalledApp {
            switch self {
            case .untouched: MadeApps.app("Orbit", "com.example.orbit", team: team)
            case .notValid: MadeApps.app("Orbit", "com.example.orbit", team: team, validity: .invalid)
            case .unread: MadeApps.app("Orbit", nil)
            case .signedAdHoc: MadeApps.app("Orbit", "com.example.orbit", team: nil, isAdHoc: true)
            }
        }
    }

    private static let place = BrowserListMakerTests.orbit.place.untrusted

    /// Whether where each of three programs connects is stored: one in the browser and one that it started from
    /// elsewhere, both signed by somebody else, and a helper of the browser's that its team signed.
    private static func stored(_ list: BrowserList, team: String = "EXAMPLETM1") -> [Bool?] {
        let others = MadeProcess.signature("com.example.planted", team: "EXAMPLETM3")
        let own = MadeProcess.signature("com.example.orbit.helper", team: team)
        let processes = [
            MadeProcess(pid: 10, path: place + "/Contents/Helpers/planted", bundle: place, signing: others),
            MadeProcess(pid: 11, bundle: place, signing: others),
            MadeProcess(pid: 12, path: place + "/Contents/Helpers/helper", bundle: place, signing: own),
        ]
        var bench = CoreBench(browsers: list)
        processes.forEach { bench.add($0) }
        bench.pass(0)
        bench.subscribe()
        bench.subscribeToSessions()
        bench.pass(100)
        let flows = processes.enumerated().map { MadeFlow($0.offset + 1, $0.element, at: 100) }
        flows.forEach { bench.send(.appeared($0.record())) }
        bench.look()
        bench.pass(1)
        bench.commit()
        #expect(bench.sink.refusals.isEmpty)
        return flows.map(bench.isFarEndKept)
    }

    /// Nothing tells a build of the person's own from one that somebody put in the browser's place, so there the
    /// browser's places come first.
    @Test(arguments: Standing.allCases, Today.allCases)
    func `a program in the person's browser is told from it, unless the browser is another build`(
        standing: Standing, today: Today
    ) async throws {
        let kept = BrowserListMakerTests.orbit
        let mac = try BrowserListMakerTests.Mac((kept, standing == .added ? .added : .defaultBrowser))
        mac.apps.install(today.app())
        mac.apps.setDefault(standing == .isDefault ? today.app() : nil)
        let isTold = today != .signedAdHoc
        #expect(try await Self.stored(mac.make().list) == [isTold, isTold, false])
    }

    /// An app has two rows where its maker changed the team. It is the one that was kept last, and not another one than
    /// the first.
    @Test(arguments: [Today.notValid, .unread], ["EXAMPLETM1", "EXAMPLETM2"])
    func `what is one of two apps kept at a place is no other build`(today: Today, team: String) async throws {
        let mac = try BrowserListMakerTests.Mac(
            (Today.untouched.app(team: "EXAMPLETM1"), .added), (Today.untouched.app(team: "EXAMPLETM2"), .added)
        )
        mac.apps.install(today.app(team: team))
        for isDefault in [false, true] {
            mac.apps.setDefault(isDefault ? today.app(team: team) : nil)
            let made = try await mac.make()
            #expect(made.apps.count == 2)
            #expect(Self.stored(made.list, team: team) == [true, true, false], "default: \(isDefault)")
        }
    }
}
