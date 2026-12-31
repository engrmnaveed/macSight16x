// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightExplain
import SightPresentation
import Synchronization
import Testing

@Suite(.timeLimit(.minutes(5)))
struct RecordingListTests {
    private static let url = URL(filePath: "/Applications/Reader.app")

    private static func app(_ signing: SigningIdentity = .ofNobody) -> InstalledApp {
        let app = RecordingApps.app()
        return InstalledApp(place: app.place, name: app.name, program: app.program, signing: signing)
    }

    private static func choose(_ list: LiveBrowsers) async throws -> BrowserCandidate {
        guard case let .app(app) = await list.chooseApp() else {
            throw TestFailure()
        }
        return app
    }

    private struct TestFailure: Error {}

    @Test func `checked programs on the shipped lists keep their own names`() async throws {
        let rig = try RecordingRig()
        let owner = try await rig.running()
        let catalog = try BrowserCatalog(decoding: rig.catalog)
        let own = try #require(catalog.entries.first { $0.programs.first?.team != nil })
        let program = try #require(own.programs.first)
        let signed = SigningIdentity(
            signingIdentifier: program.signingIdentifier, teamIdentifier: program.team,
            isPlatformBinary: false, isAdHoc: false, validity: .anchoredToApple
        )
        let list = await LiveBrowsers(owner, choose: { Self.url }, read: { _ in Self.app(signed) })
        #expect(await list.chooseApp() == .refused(.alreadyKnown(own)))
        let entries = try AgentRegistry(decoding: rig.registry).entries
        for entry in entries where entry.isSessionRoot {
            for rule in entry.rules {
                guard case let .codeSignature(team, identifier) = rule else { continue }
                let agent = SigningIdentity(
                    signingIdentifier: identifier, teamIdentifier: team,
                    isPlatformBinary: false, isAdHoc: false, validity: .anchoredToApple
                )
                let service = await LiveBrowsers(owner, choose: { Self.url }, read: { _ in Self.app(agent) })
                #expect(await service.chooseApp() == .refused(.knownAgent(entry)))
            }
        }
        #expect(try rig.count("SELECT count(*) FROM persons_browser") == 0)
        _ = await owner.stop(.quit)
    }

    @Test func `a choice clears the four places and taking it off keeps only later places`() async throws {
        let rig = try RecordingRig()
        let owner = try await rig.running()
        let list = await LiveBrowsers(owner, choose: { Self.url }, read: { _ in Self.app() })
        try await rig.record(1, by: owner, count: 1)
        #expect(try rig.places().flows == 1)
        let before = rig.apps.answers.withLock { $0.checked.count }
        await list.refresh()
        #expect(rig.apps.answers.withLock { $0.checked.count } > before)
        let chosen = try await Self.choose(list)
        #expect(await list.add(chosen) == nil)
        #expect(try rig.places() == .none)
        let added = try #require(await list.browsers?.last)
        #expect(added.reason == .added && added.clearing == nil)
        #expect(await list.chooseApp() == .refused(.alreadyListed(chosen.name)))
        #expect(await list.remove(added.id) == nil)
        #expect(await list.remove(added.id) == nil)
        try await rig.record(2, by: owner, count: 2)
        #expect(try rig.places().flows == 1)
        #expect(try rig.count("SELECT count(*) FROM persons_browser") == 0)
        _ = await owner.stop(.quit)
    }

    @Test func `an app replaced at the same path after choosing is not saved`() async throws {
        func reader(_ identifier: String) -> InstalledApp {
            Self.app(SigningIdentity(
                signingIdentifier: ObservedString(identifier), teamIdentifier: ObservedString("EXAMPLETM1"),
                isPlatformBinary: false, isAdHoc: false, validity: .anchoredToApple
            ))
        }
        let rig = try RecordingRig()
        let owner = try await rig.running()
        let found = Mutex(reader("com.example.first"))
        let list = await LiveBrowsers(owner, choose: { Self.url }, read: { _ in found.withLock(\.self) })
        let chosen = try await Self.choose(list)
        found.withLock { $0 = reader("com.example.second") }
        #expect(await list.add(chosen) == .notSaved)
        #expect(try rig.count("SELECT count(*) FROM persons_browser") == 0)
        _ = await owner.stop(.quit)
    }

    @Test func `a changed choice and a new default are checked at the answer`() async throws {
        let rig = try RecordingRig()
        let owner = try await rig.running()
        let found = Mutex<InstalledApp?>(Self.app())
        let list = await LiveBrowsers(owner, choose: { Self.url }, read: { _ in found.withLock(\.self) })
        await list.refresh()
        let first = try await Self.choose(list)
        found.withLock { $0 = nil }
        #expect(await list.add(first) == .unreadable(first.name))
        #expect(try rig.count("SELECT count(*) FROM persons_browser") == 0)
        found.withLock { $0 = Self.app() }
        let second = try await Self.choose(list)
        #expect(await list.add(first) == .notSaved)
        #expect(await list.add(second) == nil)
        let added = try #require(await list.browsers?.last)
        rig.apps.answers.withLock { $0.named = .app(Self.app()) }
        #expect(await list.remove(added.id) == .isDefault(second.name))
        #expect(await list.browsers?.last?.reason == .isDefault)
        #expect(try rig.count("SELECT count(*) FROM persons_browser") == 1)
        rig.apps.answers.withLock { $0.catalog = false }
        #expect(await !owner.listsChanged())
        await list.refresh()
        #expect(await list.isUnreadable)
        #expect(await list.browsers == nil)
        _ = await owner.stop(.quit)
    }

    @Test func `no panel is needed for a refusal and closing discards a late signature`() async throws {
        let rig = try RecordingRig()
        let owner = try await rig.running()
        let platform = SigningIdentity(
            signingIdentifier: nil, teamIdentifier: nil, isPlatformBinary: true, isAdHoc: false,
            validity: .anchoredToApple
        )
        let list = await LiveBrowsers(owner, choose: { Self.url }, read: { _ in Self.app(platform) })
        await list.refresh()
        #expect(await list.chooseApp() == .refused(.partOfMacOS(Self.app().name)))
        let sight = SigningIdentity(
            signingIdentifier: ObservedString(SightProduct.appBundleIdentifier), teamIdentifier: nil,
            isPlatformBinary: false, isAdHoc: true, validity: .invalid
        )
        let own = await LiveBrowsers(owner, choose: { Self.url }, read: { _ in Self.app(sight) })
        #expect(await own.chooseApp() == .refused(.sight))
        let blocked = RecordingWait()
        defer { blocked.release() }
        let late = await LiveBrowsers(owner, choose: { Self.url }, read: { _ in
            await blocked.wait()
            return Self.app()
        })
        let answer = Task { await late.chooseApp() }
        try await blocked.reached()
        await late.stopChoosing()
        #expect(await answer.value == nil)
        blocked.release()
        _ = await owner.stop(.quit)
    }
}
