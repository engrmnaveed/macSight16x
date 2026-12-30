// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightFlows
import Testing

/// Where no list of browsers can be made, and why whoever asked is told that there is none (store.md §19.1).
struct NoBrowserListTests {
    private static let orbit = MadeApps.app("Orbit", "com.example.orbit")

    /// An empty list in place of one that failed would have those apps' places stored, and nobody would be told.
    @Test(arguments: ["browsers", "ownListUsed", "keep", "noteOwnList"], PersonsBrowserRefusal.allCases)
    func `where the person's apps cannot be read or saved there is no list`(
        call: String, refusal: PersonsBrowserRefusal
    ) async throws {
        let mac = try BrowserListMakerTests.Mac((Self.orbit, .added))
        mac.apps.setDefault(MadeApps.app("Next", "com.example.next"))
        mac.keeper.state.withLock { $0.refusing = [call: refusal] }
        await #expect(throws: NoBrowserList.persons(refusal)) { try await mac.make() }
        // The default browser is saved last. Whether it is Sight's own can rest on where their copies are.
        #expect(mac.apps.state.withLock { $0.asked.isEmpty } == (call != "keep"), "no copy is read for no list")
        #expect(mac.apps.state.withLock { $0.askedForDefault } == (call == "keep" ? 1 : 0))
        #expect(mac.keeper.state.withLock { $0.browsers.count } == 1, "nothing was saved for a list nobody has")
        mac.keeper.state.withLock { $0.refusing = [:] }
        #expect(try await mac.make().apps.map(\.isNew) == [false, true], "so the next one still calls it new")
    }

    /// Taken for none, the browser would be off the list and nobody told. With a place that holds other apps, each of
    /// them would be a browser, and its past cleared without a question (`../decisions.md` #191).
    @Test(arguments: [nil, "/", "/Applications/Example Web.app/../..", "Example Web.app"])
    func `a default browser that cannot be shown to be one app leaves no list, and says why`(
        place: String?
    ) async throws {
        let mac = try BrowserListMakerTests.Mac((Self.orbit, .added))
        mac.apps.state.withLock { state in
            state.defaultBrowser = place.map(ObservedString.init).map { place in
                .app(InstalledApp(place: place, name: place, program: place, signing: nil))
            } ?? .notOneApp
        }
        await #expect(throws: NoBrowserList.defaultBrowserIsNotOneApp) { try await mac.make() }
        #expect(mac.keeper.state.withLock { $0.browsers.map(\.app) } == [BrowserApp(Self.orbit)], "nothing was saved")
        #expect(mac.apps.state.withLock { $0.asked.isEmpty }, "no copy is read for no list")
        mac.apps.setDefault(nil)
        #expect(try await mac.make().apps.map(\.reason) == [.added])
    }
}
