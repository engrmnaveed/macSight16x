// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
@testable import SightFlows
import Testing

/// Which places a list that is made for a Mac has, and what each covers: the programs of whoever signs the browser
/// there (store.md §19.1).
struct BrowserListPlacesTests {
    private typealias Made = BrowserListMakerTests

    // MARK: - Sight's own

    /// A helper is known by who signs the browser. One that somebody else signed was put there, and it makes no
    /// difference whether that was before the list was made or after: the list says who signs there, and not what is
    /// there. It is the same with what a browser starts from somewhere else.
    ///
    /// An app whose signature is no longer valid, or that nobody checked, was changed or is being updated. It is the
    /// browser all the same.
    @Test(arguments: [SignatureValidity.anchoredToApple, .invalid, .notChecked])
    func `a browser of Sight's own is on the list with the programs that its maker signed`(
        validity: SignatureValidity
    ) async throws {
        let mac = try Made.Mac()
        let own = try Made.ownApps(mac.shipped, validity)
        #expect(own.count == 7)
        let before = try await mac.make().list
        mac.apps.state.withLock { $0.installed = own }
        let made = try await mac.make()
        for app in own {
            let (signer, planted) = (Made.signer(of: app), BrowserSigner.team("EXAMPLETM1"))
            #expect(Made.keepsHelper(of: app, signedBy: signer, before))
            #expect(!Made.keepsHelper(of: app, signedBy: signer, made.list), "\(app.place.untrusted)")
            #expect(!Made.keepsHelper(of: app, signedBy: .notKnown, made.list), "\(app.place.untrusted)")
            #expect(Made.keepsHelper(of: app, signedBy: planted, made.list), "\(app.place.untrusted)")
            #expect(try !Made.keepsStarted(by: app, signedBy: signer, made.list), "\(app.place.untrusted)")
            #expect(try Made.keepsStarted(by: app, signedBy: planted, made.list), "\(app.place.untrusted)")
            #expect(try Made.keepsStarted(by: app, signedBy: .notKnown, made.list), "\(app.place.untrusted)")
        }
        #expect(made.apps.isEmpty, "they are there as Sight's own")
    }

    /// As in the middle of an update, or where a file of it may be run and not read. Its helpers have signatures of
    /// their own. Left off, where they connect would be stored, and nobody would be told.
    @Test func `a browser of Sight's own that cannot be read is on the list by its identifier`() async throws {
        let mac = try Made.Mac()
        let own = try Made.ownApps(mac.shipped)
        for app in own {
            try mac.apps.install(unread: app, claiming: #require(app.signing?.signingIdentifier?.untrusted))
        }
        let copied = MadeApps.app("Safari Copied", nil)
        mac.apps.install(unread: copied, claiming: "com.apple.Safari")
        let made = try await mac.make()
        for app in own {
            #expect(!Made.keepsHelper(of: app, signedBy: Made.signer(of: app), made.list), "\(app.place.untrusted)")
            #expect(!Made.keepsHelper(of: app, signedBy: .notKnown, made.list), "\(app.place.untrusted)")
            #expect(Made.keepsHelper(of: app, made.list), "somebody else's gets nothing by it")
        }
        #expect(Made.keepsHelper(of: copied, signedBy: .notKnown, made.list), "only macOS puts macOS's own anywhere")
    }

    /// Any app can call itself by a listed identifier, and macOS then gives it as a copy. Were its place on the list,
    /// what of it nobody can read could keep where it connects out of Sight's history (`../decisions.md` #175).
    @Test func `an app that only claims to be one of Sight's own has no place on the list`() async throws {
        let mac = try Made.Mac()
        let identifier = "com.google.Chrome"
        let team = "EQHXZ8M8AV"
        let claimants = [
            MadeApps.app("Another Team", identifier),
            MadeApps.app("Ad Hoc", identifier, team: team, isAdHoc: true),
            MadeApps.app("Not Apple's", identifier, team: team, validity: .validWithoutAppleAnchor),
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
            for signer in [BrowserSigner.notKnown, .team(team), .macOS] {
                #expect(Made.keepsHelper(of: app, signedBy: signer, list), "\(app.place.untrusted), \(signer)")
            }
        }
    }

    /// Nothing says whose it is but that one of Sight's own is there. Saved as the person's, it would be on the page a
    /// second time, and its place would cover whatever anybody puts into it.
    @Test func `a default browser that cannot be read is Sight's own where one of its copies is`() async throws {
        let mac = try Made.Mac()
        let own = try #require(Made.ownApps(mac.shipped).first { $0.signing?.teamIdentifier != nil })
        let unread = InstalledApp(place: own.place, name: own.name, program: own.program, signing: nil)
        try mac.apps.install(unread: own, claiming: #require(own.signing?.signingIdentifier?.untrusted))
        mac.apps.setDefault(unread)
        let made = try await mac.make()
        #expect(made.apps.isEmpty)
        #expect(mac.keeper.state.withLock { $0.browsers.isEmpty })
        #expect(!Made.keepsHelper(of: own, signedBy: Made.signer(of: own), made.list))
        #expect(Made.keepsHelper(of: own, made.list))
    }

    // MARK: - The person's

    /// Each reading stands on its own. Even a copy found only by identifier can need a later check.
    @Test func `a list reports a limited check until a fresh reading can finish it`() async throws {
        let mac = try Made.Mac((Made.orbit, .added))
        let maker = mac.maker
        let own = try #require(Made.ownApps(mac.shipped).first { $0.signing?.teamIdentifier != nil })
        let moved = MadeApps.app("Orbit", "com.example.orbit", in: "/Volumes/Work")
        let current = MadeApps.app("Today", "com.example.today")
        for app in [own, moved, Made.orbit, current] {
            let limited = InstalledApp(uncheckedAt: app.place, name: app.name)
            if app == current {
                mac.apps.setDefault(limited)
            } else {
                mac.apps.install(limited)
                if app != Made.orbit {
                    mac.apps.state.withLock { $0.claims[app.place] = app.signing?.signingIdentifier }
                }
            }
            let waiting = try await maker.make()
            #expect(waiting.hadLimitedCheck)
            if app == own || app == moved {
                #expect(!Made.keepsHelper(of: app, signedBy: Made.signer(of: app), waiting.list))
                #expect(Made.keepsHelper(of: app, signedBy: .team("EXAMPLETM3"), waiting.list))
            }
            mac.apps.remove(limited)
            try mac.apps.install(unread: app, claiming: #require(app.signing?.signingIdentifier?.untrusted))
            if app == current {
                mac.apps.setDefault(MadeApps.app("Today", nil))
            }
            #expect(try await !maker.make().hadLimitedCheck)
        }
    }

    @Test func `a new default under a listed identifier covers its own team even when neither check finished`()
        async throws
    {
        let mac = try Made.Mac()
        let listed = try #require(Made.ownApps(mac.shipped).first { $0.signing?.teamIdentifier != nil })
        let identifier = try #require(listed.signing?.signingIdentifier)
        let build = MadeApps.app("Orbit", identifier.untrusted, team: "EXAMPLETM2")
        let signer = Made.signer(of: build)
        let other = BrowserSigner.team("EXAMPLETM3")
        let first = try Made.Mac()
        first.apps.install(build)
        first.apps.setDefault(build)
        let read = try await first.make()
        #expect(!Made.keepsHelper(of: build, signedBy: signer, read.list))
        #expect(Made.keepsHelper(of: build, signedBy: other, read.list))

        // No earlier row can tell the second Mac who signs this browser.
        let limited = InstalledApp(uncheckedAt: build.place, name: build.name)
        mac.apps.install(limited)
        mac.apps.state.withLock { $0.claims[build.place] = identifier }
        mac.apps.setDefault(limited)
        let waiting = try await mac.make()
        #expect(waiting.apps.isEmpty && mac.keeper.state.withLock { $0.browsers.isEmpty })
        #expect(!Made.keepsHelper(of: build, signedBy: signer, waiting.list))
        #expect(!Made.keepsHelper(of: build, signedBy: other, waiting.list))

        mac.apps.remove(limited)
        mac.apps.install(build)
        mac.apps.setDefault(build)
        let checked = try await mac.make()
        #expect(checked.list == read.list)
        #expect(checked.apps.map(\.reason) == [.isDefault])
    }

    /// The same rule as for Sight's own, by the team of the app's own program.
    @Test(arguments: [PersonsBrowser.Ground.added, .defaultBrowser])
    func `an app of the person's covers the programs that its own team signed`(
        ground: PersonsBrowser.Ground
    ) async throws {
        let mac = try Made.Mac((Made.orbit, ground))
        mac.apps.install(Made.orbit)
        if ground == .defaultBrowser {
            mac.apps.setDefault(Made.orbit)
        }
        let list = try await mac.make().list
        for (signer, isKept) in [
            (BrowserSigner.team("EXAMPLETM1"), false), (.notKnown, false), (.team("EXAMPLETM2"), true), (.macOS, true),
        ] {
            #expect(Made.keepsHelper(of: Made.orbit, signedBy: signer, list) == isKept, "\(signer)")
        }
        #expect(try !Made.keepsStarted(by: Made.orbit, signedBy: .team("EXAMPLETM1"), list))
        #expect(try Made.keepsStarted(by: Made.orbit, signedBy: .team("EXAMPLETM2"), list))
    }

    /// The browser may be another build by now: one that the person made, or that its maker signs under another team.
    /// Its programs are the browser's all the same, and nobody would be told that they are not. The same over the table
    /// that lasts is `PersonsBrowserListTests`', in the store's package.
    @Test(arguments: [PersonsBrowser.Ground.added, .defaultBrowser], [true, false])
    func `an app of the person's that somebody else signs today covers the programs of both`(
        ground: PersonsBrowser.Ground, isDefault: Bool
    ) async throws {
        for (today, isKnown) in [
            (MadeApps.app("Orbit", "com.example.orbit", team: "EXAMPLETM2"), true),
            (MadeApps.app("Orbit", "com.example.orbit", isAdHoc: true), false),
        ] {
            let mac = try Made.Mac((Made.orbit, ground))
            mac.apps.install(today)
            mac.apps.setDefault(isDefault ? today : nil)
            let made = try await mac.make()
            for signer in [BrowserSigner.team("EXAMPLETM1"), .team("EXAMPLETM2"), .notKnown] {
                #expect(!Made.keepsHelper(of: today, signedBy: signer, made.list), "\(signer)")
            }
            #expect(Made.keepsHelper(of: today, signedBy: .team("EXAMPLETM3"), made.list) == isKnown)
            #expect(made.apps.count == (isDefault && isKnown ? 2 : 1), "as the table keeps them")
        }
    }

    /// As one that was moved and is being updated. Left off, where its helpers connect would be stored, and nobody
    /// would be told. It covers no more than a copy that can be read.
    @Test(arguments: [nil, SignatureValidity.invalid, .notChecked])
    func `a copy of the person's app that cannot be checked covers what is signed as the app is kept`(
        validity: SignatureValidity?
    ) async throws {
        let mac = try Made.Mac((Made.orbit, .added))
        let copy = MadeApps.app(
            "Orbit", "com.example.orbit", in: "/Volumes/Work", validity: validity ?? .anchoredToApple
        )
        if validity == nil {
            mac.apps.install(unread: copy, claiming: "com.example.orbit")
        } else {
            mac.apps.install(copy)
        }
        // Any app can claim the identifier.
        let claimants = [
            MadeApps.app("Another Team", "com.example.orbit", team: "EXAMPLETM2", validity: validity ?? .invalid),
            MadeApps.app("Ad Hoc", "com.example.orbit", isAdHoc: true),
            MadeApps.app("Not Apple's", "com.example.orbit", validity: .validWithoutAppleAnchor),
        ]
        claimants.forEach { mac.apps.install($0) }
        let list = try await mac.make().list
        for signer in [BrowserSigner.team("EXAMPLETM1"), .notKnown] {
            #expect(!Made.keepsHelper(of: copy, signedBy: signer, list), "\(signer)")
            for other in claimants {
                #expect(Made.keepsHelper(of: other, signedBy: signer, list), "\(other.place.untrusted), \(signer)")
            }
        }
        #expect(Made.keepsHelper(of: copy, signedBy: .team("EXAMPLETM2"), list))
        #expect(mac.keeper.state.withLock { $0.browsers.map(\.app) } == [BrowserApp(Made.orbit)], "no copy is saved")
    }

    /// Nobody can tell who signs there, so whatever is there, and whatever it starts, is taken for the browser's.
    @Test func `an app of the person's that no team signed covers all that is in it`() async throws {
        let unsigned = MadeApps.app("Plain", nil)
        let mac = try Made.Mac((unsigned, .added))
        mac.apps.install(unsigned)
        let list = try await mac.make().list
        for signer in [BrowserSigner.team("EXAMPLETM1"), .macOS, .notKnown] {
            #expect(!Made.keepsHelper(of: unsigned, signedBy: signer, list), "\(signer)")
            #expect(try !Made.keepsStarted(by: unsigned, signedBy: signer, list), "\(signer)")
        }
    }
}
