// SPDX-License-Identifier: Apache-2.0

import AppKit
import Observation
import SightActorsCore
import SightCore
import SightExplain
import SightFlows
import SightPresentation
import SightStore
import Synchronization
import UniformTypeIdentifiers

/// Only this side of the sheet knows a choice's place and signature.
@MainActor
@Observable
final class LiveBrowsers: BrowserListService {
    private struct Choice {
        let candidate: BrowserCandidate
        let url: URL
        let found: InstalledApp
    }

    private(set) var browsers: [ListedBrowser]?
    private(set) var isUnreadable = false
    private let owner: LiveWiring<RealParts>
    private let choose: (@MainActor () async -> URL?)?
    private let read: @Sendable (URL) async -> InstalledApp?
    @ObservationIgnored private var panel: NSOpenPanel?
    @ObservationIgnored private var stopReading: (() -> Void)?
    @ObservationIgnored private var choice: Choice?
    @ObservationIgnored private var number = 0
    @ObservationIgnored private var reading = 0

    init(
        _ owner: LiveWiring<RealParts>, choose: (@MainActor () async -> URL?)? = nil,
        read: @escaping @Sendable (URL) async -> InstalledApp?
    ) {
        self.owner = owner
        self.choose = choose
        self.read = read
    }

    func refresh() async {
        await owner.checkDefaultBrowser()
        await load()
    }

    private func load() async {
        reading += 1
        let call = reading
        let result = await owner.listed { [weak self] in
            Task { @MainActor in await self?.load() }
        }
        guard call == reading else { return }
        (browsers, isUnreadable) = result
    }

    private func open() async -> URL? {
        if let choose {
            return await choose()
        }
        guard let window = NSApp.keyWindow else { return nil }
        let picker = NSOpenPanel()
        panel = picker
        defer {
            if panel === picker {
                panel = nil
            }
        }
        picker.allowedContentTypes = [.applicationBundle]
        picker.allowsMultipleSelection = false
        picker.canChooseDirectories = false
        return await picker.beginSheetModal(for: window) == .OK ? picker.url : nil
    }

    func stopChoosing() {
        number += 1
        choice = nil
        panel?.cancel(nil)
        stopReading?()
        stopReading = nil
    }

    /// Even a disk that has gone away must not keep a closed sheet waiting for the signature.
    private func inspect(_ url: URL) async -> InstalledApp? {
        let (apps, end) = AsyncStream<InstalledApp>.makeStream()
        let work = Task { [read] in
            if let found = await read(url) {
                end.yield(found)
            }
            end.finish()
        }
        stopReading = {
            work.cancel()
            end.finish()
        }
        for await app in apps {
            return app
        }
        return nil
    }

    func chooseApp() async -> BrowserChoice? {
        stopChoosing()
        let call = number
        guard let url = await open(), call == number else { return nil }
        let found = await inspect(url)
        guard call == number else { return nil }
        stopReading = nil
        guard let found, found.signing != nil, BrowserApp(found) != nil else {
            return .refused(.unreadable(ObservedString(url.lastPathComponent)))
        }
        let refusal = await owner.refusal(of: found)
        guard call == number else { return nil }
        if let refusal {
            return .refused(refusal)
        }
        let app = BrowserCandidate(number: call, name: found.name)
        choice = Choice(candidate: app, url: url, found: found)
        return .app(app)
    }

    func add(_ app: BrowserCandidate) async -> BrowserListRefusal? {
        guard let chosen = choice, chosen.candidate == app else { return .notSaved }
        choice = nil
        let first = chosen.found
        guard let found = await read(chosen.url), found.signing != nil else { return .unreadable(app.name) }
        if let refusal = await owner.refusal(of: found) {
            return refusal
        }
        guard first == found, BrowserApp(first) == BrowserApp(found),
              first.program.untrusted.utf8.elementsEqual(found.program.untrusted.utf8) else { return .notSaved }
        let edit = await owner.addBrowser(found)
        await load()
        return edit.refusal
    }

    func remove(_ id: ListedBrowser.ID) async -> BrowserListRefusal? {
        let edit = await owner.takeOffBrowser(PersonsBrowserID(rawValue: id.number))
        await load()
        return edit.refusal
    }
}

extension LiveWiring where Parts == RealParts {
    func listed(onChange: @escaping @Sendable () -> Void) -> ([ListedBrowser]?, Bool) {
        browsersChanged = onChange
        guard standing != .over, standing != .noLists, !changes.defaultUnknown, !changes.unreadable,
              let store = started.store, let made = store.state.withLock(\.made)
        else { return (nil, standing != .notStarted && standing != .starting) }
        let clearing: ListedBrowser.Clearing? = switch store.flows.clearing {
        case .underWay: .underWay
        case let .failed(.noRoom(needed)): .noRoom(needed: needed)
        case .failed(.databaseFailed): .waiting
        case nil: nil
        }
        let pending = store.state.withLock { state in
            if clearing == nil, !changes.isOwed {
                state.clearing.removeAll()
            }
            return state.clearing
        }
        let rows = ListedBrowser.list(made).map { row in
            guard pending.contains(PersonsBrowserID(rawValue: row.id.number)) else { return row }
            return ListedBrowser(
                id: row.id, name: row.name, reason: row.reason, clearing: clearing, place: row.place,
                isMissing: row.isMissing
            )
        }
        return (rows, false)
    }

    func refusal(of found: InstalledApp) -> BrowserListRefusal? {
        guard standing != .over, let made = started.store?.state.withLock(\.made), let app = BrowserApp(found)
        else { return .notSaved }
        if Self.matches(found.signing?.signingIdentifier, SightProduct.appBundleIdentifier)
            || found.place.untrusted.utf8.elementsEqual(Bundle.main.bundlePath.utf8)
        {
            return .sight
        }
        if let known = made.entries.first(where: { entry in
            entry.programs.contains { program in
                guard let signing = found.signing, signing.validity == .anchoredToApple, !signing.isAdHoc,
                      Self.matches(signing.signingIdentifier, program.signingIdentifier.untrusted) else { return false }
                return program.team.map { Self.matches(signing.teamIdentifier, $0.untrusted) } ?? signing.isPartOfMacOS
            }
        }) {
            return .alreadyKnown(known)
        }
        if found.signing?.isPartOfMacOS == true {
            return .partOfMacOS(found.name)
        }
        if let known = made.apps.first(where: { row in
            if row.app.place.untrusted.utf8.elementsEqual(app.place.untrusted.utf8) {
                return true
            }
            guard let other = row.app.signature, let team = other.teamIdentifier, app.signature != nil else {
                return false
            }
            return Self.matches(found.signing?.teamIdentifier, team)
                && Self.matches(found.signing?.signingIdentifier, other.signingIdentifier)
        }) {
            return .alreadyListed(known.app.name)
        }
        if let match = made.pair.checkedMatcher.recognize(found), match.entry.isSessionRoot {
            return .knownAgent(match.entry)
        }
        return nil
    }

    private static func matches(_ observed: ObservedString?, _ expected: String) -> Bool {
        guard let observed, !observed.isTruncated else { return false }
        return observed.untrusted.utf8.elementsEqual(expected.utf8)
    }
}
