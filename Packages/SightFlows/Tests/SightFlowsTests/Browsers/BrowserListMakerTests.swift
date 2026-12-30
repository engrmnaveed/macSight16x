// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
@testable import SightFlows
import Testing

/// The list of browsers as it is made for a Mac: from the files the app ships with, over made-up apps (store.md §19).
struct BrowserListMakerTests {
    private struct Mac {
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

        func make() async throws(PersonsBrowserRefusal) -> MadeBrowserList {
            try await maker.make()
        }
    }

    private static let orbit = MadeApps.app("Orbit", "com.example.orbit")

    /// Whether where a helper of an app connects may be stored. No list has the helper's own signature.
    private static func keepsHelper(of app: InstalledApp, _ list: BrowserList) -> Bool {
        let helper = app.place.untrusted + "/Contents/Frameworks/Helper.app/Contents/MacOS/Helper"
        return keeps(helper, "com.example.a-helper", list)
    }

    private static func keeps(
        _ path: String, _ identifier: String, team: String? = "EXAMPLETM1", _ list: BrowserList
    ) -> Bool {
        list.keepsFarEnds(
            ofProgramAt: .known(ObservedString(path)),
            signing: .known(MadeProcess.signature(identifier, team: team, isPlatformBinary: team == nil))
        )
    }

    /// Each browser of Sight's own list, as an app that is installed.
    private static func ownApps(_ shipped: ShippedLists) throws -> [InstalledApp] {
        try shipped.browsers.entries.filter { $0.kind == .browser }.map { entry in
            let own = try #require(entry.programs.first)
            return MadeApps.app(
                entry.name.untrusted, own.signingIdentifier.untrusted, team: own.team?.untrusted,
                in: own.team == nil ? "/System/Volumes/Preboot/Cryptexes/App/System/Applications" : "/Volumes/Work"
            )
        }
    }

    // MARK: - Sight's own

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

    @Test func `a browser of Sight's own is on the list with all that its app holds`() async throws {
        let mac = try Mac()
        let own = try Self.ownApps(mac.shipped)
        #expect(own.count == 7)
        let before = try await mac.make().list
        mac.apps.state.withLock { $0.installed = own }
        let after = try await mac.make()
        for app in own {
            #expect(Self.keepsHelper(of: app, before))
            #expect(!Self.keepsHelper(of: app, after.list), "\(app.place.untrusted)")
        }
        #expect(after.apps.isEmpty, "they are there as Sight's own")
    }

    /// Any app can call itself by a listed identifier, and macOS then gives it as a copy. Were its place on the list,
    /// it could keep where it connects out of Sight's history (`../decisions.md` #175).
    @Test func `an app that only claims to be one of Sight's own has no place on the list`() async throws {
        let mac = try Mac()
        let identifier = "com.google.Chrome"
        let team = "EQHXZ8M8AV"
        let claimants = [
            MadeApps.app("Another Team", identifier),
            MadeApps.app("Ad Hoc", identifier, team: team, isAdHoc: true),
            MadeApps.app("Platform", identifier, team: nil),
            MadeApps.app("Safari By Team", "com.apple.Safari"),
            // Copies of macOS's own, to which anything can have been added.
            MadeApps.app("Safari Copied", "com.apple.Safari", team: nil),
            MadeApps.app("Safari Copied", "com.apple.Safari", team: nil, in: "/System/Volumes/Data/Example"),
        ]
        // Apps that are given the signature of a program which is not in them.
        let folder = "/System/Volumes/Preboot/Example"
        let outside = [
            (MadeApps.app("Outside", identifier, team: team), "/opt/example/Chrome"),
            (MadeApps.app("Led Out", identifier, team: team), "/Applications/Example Led Out.app/../Chrome"),
            (
                MadeApps.app("Led Out", "com.apple.Safari", team: nil, in: folder),
                folder + "/Example Led Out.app/../Safari"
            ),
        ].map { app, program in
            InstalledApp(place: app.place, name: app.name, program: ObservedString(program), signing: app.signing)
        }
        mac.apps.state.withLock { $0.installed = claimants + outside }
        let list = try await mac.make().list
        for app in claimants + outside {
            #expect(Self.keepsHelper(of: app, list), "\(app.place.untrusted)")
        }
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
        #expect(!BrowserRule.isBrowsersOwn(.known(ObservedString(path)), signing, in: made.list))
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
            #expect(!Self.keepsHelper(of: app, made.list))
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
        #expect(Self.keepsHelper(of: another, made.list), "another maker's app of the same identifier")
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
        #expect(!Self.keepsHelper(of: app, made.list), "the place it is kept with stays")
        #expect(!Self.keepsHelper(of: moved, made.list))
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
        #expect(!Self.keepsHelper(of: own, made.list), "its place counts all the same")
    }

    // MARK: - Where there is no list

    /// An empty list in place of one that failed would have those apps' places stored, and nobody would be told.
    @Test(arguments: ["browsers", "ownListUsed", "keep", "noteOwnList"], PersonsBrowserRefusal.allCases)
    func `where the person's apps cannot be read or saved there is no list`(
        call: String, refusal: PersonsBrowserRefusal
    ) async throws {
        let mac = try Mac((Self.orbit, .added))
        mac.apps.setDefault(MadeApps.app("Next", "com.example.next"))
        mac.keeper.state.withLock { $0.refusing = [call: refusal] }
        await #expect(throws: refusal) { try await mac.make() }
        #expect(mac.apps.state.withLock { $0.asked.isEmpty }, "no copy is read for a list that cannot be")
        #expect(mac.apps.state.withLock { $0.askedForDefault } == (call == "keep" ? 1 : 0))
        #expect(mac.keeper.state.withLock { $0.browsers.count } == 1, "nothing was saved for a list nobody has")
        mac.keeper.state.withLock { $0.refusing = [:] }
        #expect(try await mac.make().apps.map(\.isNew) == [false, true], "so the next one still calls it new")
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
