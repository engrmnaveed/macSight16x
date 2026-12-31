// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
@testable import SightFlows
import Testing

/// The list of browsers as it is made for a Mac: from the files the app ships with, over made-up apps (store.md §19).
/// What the places on it cover is `BrowserListPlacesTests`', and where there can be no list `NoBrowserListTests`'.
struct BrowserListMakerTests {
    struct Mac {
        let apps = MadeApps()
        let keeper: MadeKeeper
        let shipped: ShippedLists

        init(_ kept: (InstalledApp, PersonsBrowser.Ground)...) throws {
            keeper = MadeKeeper(kept)
            shipped = try BundledListsTests.shipped()
        }

        var maker: BrowserListMaker {
            BrowserListMaker(shipped: shipped, persons: keeper, apps: apps)
        }

        func make() async throws(NoBrowserList) -> MadeBrowserList {
            try await maker.make()
        }
    }

    private static func keeps(
        _ path: String, _ identifier: String, team: String? = "EXAMPLETM1", _ list: BrowserList
    ) -> Bool {
        list.keepsFarEnds(
            ofProgramAt: .known(ObservedString(path)),
            signing: .known(MadeProcess.signature(identifier, team: team, isPlatformBinary: team == nil))
        )
    }

    // MARK: - Sight's own

    /// A check left behind gives the app's place alone. No browser loses its place or has its connections'
    /// far ends kept for that.
    @Test func `the list covers all three kinds of browser when only their places could be read`() async throws {
        let mac = try Mac((Self.orbit, .added))
        let known = try #require(Self.ownApps(mac.shipped).first { $0.signing?.teamIdentifier != nil })
        let current = MadeApps.app("Default", nil)
        func unread(_ app: InstalledApp) -> InstalledApp {
            InstalledApp(uncheckedAt: app.place, name: app.name)
        }
        let copy = unread(known)
        mac.apps.install(copy, unread(Self.orbit))
        mac.apps.state.withLock { $0.claims[copy.place] = known.signing?.signingIdentifier }
        mac.apps.setDefault(unread(current))
        let made = try await mac.make()
        #expect(made.apps.map(\.reason) == [.added, .isDefault])
        #expect(made.apps.allSatisfy { !$0.isMissing })
        for app in [copy, current, Self.orbit] {
            var process = MadeProcess.app(40, app.place.untrusted)
            process.signedAt = nil
            let stored = try FlowProcess(process.record(at: 0), personUserID: 501)
            #expect(stored.signing.value == nil && stored.signing.unknownCode == .notReported)
            let decision = BrowserRule.decision(for: stored.program, of: nil, in: made.list)
            #expect(decision == (app == copy ? .unreadInPlace : .browser))
            #expect(!Self.keepsHelper(of: app, signedBy: .notKnown, made.list))
        }
        #expect(!Self.keepsHelper(of: copy, signedBy: Self.signer(of: known), made.list))
        #expect(!Self.keepsHelper(of: Self.orbit, made.list))
        #expect(!Self.keepsHelper(of: current, made.list))
    }

    @Test(arguments: [PersonsBrowser.Ground.added, .defaultBrowser])
    func `a kept place covers another team's build across a timeout until the next check`(
        ground: PersonsBrowser.Ground
    ) async throws {
        let mac = try Mac((Self.orbit, ground))
        let today = MadeApps.app("Orbit", "com.example.orbit", team: "EXAMPLETM2")
        let limited = InstalledApp(uncheckedAt: today.place, name: today.name)
        let other = BrowserSigner.team("EXAMPLETM3")
        mac.apps.install(today)
        let read = try await mac.make()
        #expect(read.apps.map(\.reason) == [ground == .added ? .added : .wasDefault])
        #expect(!Self.keepsHelper(of: today, signedBy: Self.signer(of: today), read.list))
        #expect(Self.keepsHelper(of: today, signedBy: other, read.list))
        mac.apps.remove(today)
        mac.apps.install(limited)
        let waiting = try await mac.make()
        #expect(!Self.keepsHelper(of: today, signedBy: Self.signer(of: today), waiting.list))
        #expect(!Self.keepsHelper(of: today, signedBy: other, waiting.list))
        #expect(!Self.keepsHelper(of: today, waiting.list))
        #expect(!Self.keeps("/opt/example/Orbit", "com.example.orbit", waiting.list))
        mac.apps.remove(limited)
        mac.apps.install(today)
        #expect(try await mac.make().list == read.list)
        // A completed check that cannot read this build still leaves the kept signer alone (§19.1).
        mac.apps.remove(today)
        mac.apps.install(unread: today, claiming: "com.example.orbit")
        let unread = try await mac.make()
        #expect(!Self.keepsHelper(of: today, unread.list))
        #expect(Self.keepsHelper(of: today, signedBy: Self.signer(of: today), unread.list))
    }

    @Test func `with nothing else the list is Sight's own, and its number is noted once`() async throws {
        let mac = try Mac()
        let made = try await mac.make()
        #expect(made.list == BrowserList(own: [], defaultBrowser: [], added: [], signaturesOf: mac.shipped.pair))
        #expect(made.entries == mac.shipped.browsers.entries)
        #expect(made.apps.isEmpty)
        _ = try await mac.make()
        #expect(mac.keeper.state.withLock { $0.ownListUsed } == mac.shipped.browsers.sequence)
        #expect(mac.keeper.state.withLock { $0.notes } == 1)
        #expect(made.earlierOwnList == nil, "before the first there was none to compare with")
    }

    /// The store clears by a list as soon as it has one, for good, so a later list of Sight's own is shown first. One
    /// that was only made was shown to nobody yet: Sight can quit, or the next one be made for another reason.
    @Test func `a later list of Sight's own says so until somebody says that it is used`() async throws {
        let mac = try Mac()
        let own = mac.shipped.browsers.sequence
        mac.keeper.state.withLock { $0.ownListUsed = own - 1 }
        for _ in 1 ... 2 {
            #expect(try await mac.make().earlierOwnList == own - 1)
        }
        #expect(mac.keeper.state.withLock { $0.notes } == 0)
        try await mac.maker.noteOwnListUsed()
        #expect(mac.keeper.state.withLock { $0.ownListUsed } == own)
        #expect(try await mac.make().earlierOwnList == nil)
    }

    /// Were the higher number kept, the browsers that the later list adds would join it again with nobody told.
    @Test func `an older Sight notes its own number, so that the later one says so again`() async throws {
        let mac = try Mac()
        let own = mac.shipped.browsers.sequence
        mac.keeper.state.withLock { $0.ownListUsed = own + 1 }
        #expect(try await mac.make().earlierOwnList == nil)
        #expect(mac.keeper.state.withLock { $0.ownListUsed } == own)
    }

    /// Its signature is on the list and says nothing of who it connects for. It is no app, and none is looked for.
    @Test func `what connects for web pages is called no browser by the list that is made`() async throws {
        let mac = try Mac((Self.orbit, .added))
        let made = try await mac.make()
        let program = try #require(made.entries.first { $0.kind == .webViews }?.programs.first)
        let identifier = program.signingIdentifier.untrusted
        let path = "/System/Library/Example/" + identifier
        #expect(!Self.keeps(path, identifier, team: nil, made.list))
        let signing = FlowFact.known(MadeProcess.signature(identifier, team: nil, isPlatformBinary: true))
        let own = FlowProgram(path: .known(ObservedString(path)), signing: signing)
        #expect(!BrowserRule.isBrowsersOwn(own, in: made.list))
        #expect(!mac.apps.state.withLock { $0.asked.contains(identifier) })
    }

    // MARK: - The default browser

    @Test func `a default browser is saved as it is seen, and stays once another is`() async throws {
        let mac = try Mac()
        mac.apps.install(Self.orbit)
        mac.apps.setDefault(Self.orbit)
        let first = try await mac.make()
        #expect(first.apps.map(\.reason) == [.isDefault])
        #expect(first.apps.map(\.isNew) == [true])
        #expect(!Self.keepsHelper(of: Self.orbit, first.list))
        #expect(try await mac.make().apps.map(\.isNew) == [false])

        let next = MadeApps.app("Next", "com.example.next")
        mac.apps.install(next)
        mac.apps.setDefault(next)
        let second = try await mac.make()
        #expect(second.apps.map(\.reason) == [.wasDefault, .isDefault])
        #expect(second.apps.map(\.isNew) == [false, true])
        for app in [Self.orbit, next] {
            #expect(!Self.keepsHelper(of: app, second.list))
        }
        // Nor is it forgotten where macOS names none for a while.
        mac.apps.setDefault(nil)
        let third = try await mac.make()
        #expect(third.apps.map(\.reason) == [.wasDefault, .wasDefault])
        #expect(!Self.keepsHelper(of: next, third.list))
    }

    @Test func `a default browser of Sight's own is not saved, and one that only claims to be is`() async throws {
        let mac = try Mac()
        for app in try Self.ownApps(mac.shipped) {
            mac.apps.setDefault(app)
            let made = try await mac.make()
            #expect(made.apps.isEmpty)
            #expect(!Self.keepsHelper(of: app, signedBy: Self.signer(of: app), made.list))
            #expect(Self.keepsHelper(of: app, made.list), "its place is the listed signer's")
        }
        let claimant = MadeApps.app("Claimant", "com.google.Chrome", team: "EQHXZ8M8AV", isAdHoc: true)
        mac.apps.setDefault(claimant)
        let made = try await mac.make()
        #expect(made.apps.map(\.app.signature) == [nil], "it is known by its place alone")
        #expect(!Self.keepsHelper(of: claimant, made.list))
    }

    /// It is the person's browser whoever signed it, and also where nobody can say who did: a program that may be run
    /// and not read, or an app in the middle of an update.
    @Test func `a default browser whose signature cannot be read is on the list by its place`() async throws {
        let mac = try Mac()
        let unread = MadeApps.app("Unread", nil)
        mac.apps.setDefault(unread)
        let made = try await mac.make()
        #expect(made.apps.map(\.reason) == [.isDefault])
        #expect(made.apps.map(\.app.signature) == [nil])
        #expect(!Self.keepsHelper(of: unread, made.list))
        mac.apps.setDefault(nil)
        #expect(try await !Self.keepsHelper(of: unread, mac.make().list), "it was saved")
    }

    @Test func `an app the person added stays theirs while it is the default browser`() async throws {
        let mac = try Mac((Self.orbit, .added))
        mac.apps.setDefault(Self.orbit)
        #expect(try await mac.make().apps.map(\.reason) == [.isDefault])
        mac.apps.setDefault(nil)
        #expect(try await mac.make().apps.map(\.reason) == [.added])
    }

    // MARK: - An app that was moved

    /// The helpers of an app are known by where they are alone. Without this, a moved app's would be stored for good.
    @Test func `an app that was moved is on the list with its helpers, and leaves it with them`() async throws {
        let mac = try Mac((Self.orbit, .added))
        let moved = MadeApps.app("Orbit", "com.example.orbit", in: "/Volumes/Work")
        let another = MadeApps.app("Another", "com.example.orbit", team: "EXAMPLETM2")
        mac.apps.install(moved, another)
        let made = try await mac.make()
        #expect(!Self.keepsHelper(of: Self.orbit, made.list), "its old place stays")
        #expect(!Self.keepsHelper(of: moved, made.list))
        #expect(
            Self.keepsHelper(of: another, signedBy: .notKnown, made.list), "another maker's app of the same identifier"
        )
        #expect(!Self.keeps("/opt/example/Orbit", "com.example.orbit", made.list), "its own program, anywhere")
        #expect(made.apps.map(\.isMissing) == [true])
        #expect(mac.keeper.state.withLock { $0.browsers.count } == 1, "the copy is no app of its own")

        mac.keeper.state.withLock { $0.browsers = [] }
        #expect(try await Self.keepsHelper(of: moved, mac.make().list))
    }

    /// A program that runs there has the path the link leads to. With a signature macOS may name the copy as well, and
    /// need not: here it is asked for none of that identifier, and with no signature it can't be.
    @Test(arguments: [nil, "com.example.orbit"], [PersonsBrowser.Ground.added, .defaultBrowser])
    func `an app whose place has become a link is on the list where it leads too`(
        identifier: String?, ground: PersonsBrowser.Ground
    ) async throws {
        let app = MadeApps.app("Orbit", identifier)
        let moved = MadeApps.app("Orbit", nil, in: "/Volumes/Work")
        let mac = try Mac((app, ground))
        mac.apps.install(moved)
        #expect(try await Self.keepsHelper(of: moved, mac.make().list))

        mac.apps.link(app, to: moved)
        let made = try await mac.make()
        #expect(!made.hadLimitedCheck, "following a link asks only where it leads")
        #expect(!Self.keepsHelper(of: app, made.list), "the place it is kept with stays")
        #expect(!Self.keepsHelper(of: moved, made.list))
        // Whoever put the link there may have led it to somebody else's app.
        #expect(Self.keepsHelper(of: moved, signedBy: .team("EXAMPLETM2"), made.list) == (identifier != nil))
        #expect(made.apps.map(\.isMissing) == [false])
        #expect(made.apps.map(\.app) == [BrowserApp(app)], "the row is as it was")
        #expect(mac.keeper.state.withLock { $0.browsers.map(\.app) } == [BrowserApp(app)])

        mac.keeper.state.withLock { $0.browsers = [] }
        #expect(try await Self.keepsHelper(of: moved, mac.make().list), "it leaves the list with the app")
    }

    @Test func `an app with no signature is on the list at its place alone`() async throws {
        let unsigned = MadeApps.app("Plain", nil)
        let mac = try Mac((unsigned, .added))
        mac.apps.install(unsigned)
        let made = try await mac.make()
        #expect(!Self.keepsHelper(of: unsigned, made.list))
        #expect(made.apps.map(\.isMissing) == [false])
        #expect(made.list.personsSignatures == BrowserList.PersonsSignatures())
    }

    @Test func `an app that Sight's own list has too is shown as Sight's own`() async throws {
        let shipped = try BundledListsTests.shipped()
        let own = try #require(Self.ownApps(shipped).first { $0.signing?.teamIdentifier != nil })
        let mac = try Mac((own, .added), (Self.orbit, .added))
        let made = try await mac.make()
        #expect(made.apps.map(\.app.name) == [Self.orbit.name])
        #expect(!Self.keepsHelper(of: own, signedBy: Self.signer(of: own), made.list), "its place counts all the same")
    }

    @Test func `printing a list that was made shows nothing of it`() async throws {
        let made = try await Mac((Self.orbit, .added)).make()
        for value in [made, made.apps] as [Any] {
            for form in RedactionTests.printed(value) {
                #expect(!form.lowercased().contains("orbit") && !form.contains("Applications"))
            }
        }
    }
}
