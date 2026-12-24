// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for the rule that one file reaches macOS's login items, that no package takes the person's own
// defaults or holds others, and that SwiftUI saves nothing by itself (`LoginItemsCheck` in
// Scripts/check-imports.swift). Each marked line says after `expect:` what the rule must find there. The check reads
// this file as each file that may hold some of it, as a source of a package, as a test of one, as a second file of the
// app's, as the filter and as the helper, and fails unless it refuses exactly the lines that may not stand in the file
// it is read as.
// This file is never built: no target or package includes Scripts/. Unmarked lines must pass everywhere.

import AppKit
import Foundation
import ServiceManagement // expect: login items
import SightCore
import SwiftUI

/// Through `SMAppService` of `ServiceManagement`, not `UserDefaults.standard` or `@AppStorage`: a comment is no code.
let names = ["ServiceManagement", "SMAppService", "UserDefaults.standard", "UserDefaults()", "@AppStorage"]

func add() throws {
    try SMAppService.mainApp.register() // expect: login items
    try SMAppService // expect: login items
        .mainApp
        .unregister()
    _ = SMLoginItemSetEnabled(names[0] as CFString, true) // expect: login items
    print("\(SMAppService.mainApp.status)") // expect: login items
}

func remember() {
    UserDefaults.standard.set(1, forKey: names[0]) // expect: own defaults
    let own = UserDefaults // expect: own defaults
        .standard
    own.set(1, forKey: names[1])
}

struct Kept {
    let given: UserDefaults // expect: defaults
    var perhaps: UserDefaults? // expect: defaults
    var several: [String: UserDefaults] = [:] // expect: defaults
    let made = UserDefaults() // expect: defaults
    let named = UserDefaults(suiteName: names[2]) // expect: defaults
    let inMemory: MemoryDefaults
    let standard: UserDefaultsLike

    func keep(_ store: UserDefaults) { // expect: defaults
        store.set(1, forKey: names[4])
        CFPreferencesSetAppValue(names[0] as CFString, nil, names[1] as CFString) // expect: defaults
    }
}

/// The person's own by `.standard` alone, which other types have too.
struct Taken {
    var kept: UserDefaults = .standard // expect: own defaults
    var perhaps: UserDefaults? = .standard // expect: own defaults
    var rule: SamplingRule = .standard
    var defaultsRule: SamplingRule = .standard

    func taken() -> UserDefaults { // expect: own defaults
        .standard
    }

    mutating func hand(_ given: Updater?, isDemo: Bool) {
        start(rule: .standard, defaults: .standard) // expect: own defaults
        start(rule: .standard, defaults: given?.defaults ?? .standard) // expect: own defaults
        start(rule: .standard, storage: isDemo ? nil : .standard) // expect: own defaults
        given?.defaults = .standard // expect: own defaults
        given?.userDefaults = // expect: own defaults
            .standard
        start(defaults: given?.defaults, rule: .standard)
        start(defaults: SamplingRule.standard)
        rule = given == nil ? .standard : rule
    }
}

final class OtherDefaults: UserDefaults {} // expect: defaults

struct SavedView: View {
    @AppStorage("appearance") private var appearance = "" // expect: saved by SwiftUI
    @SceneStorage("tab") private var tab = "" // expect: saved by SwiftUI
    @SwiftUI.AppStorage("rate") private var rate = 1 // expect: saved by SwiftUI
    @State private var appStorage = names
    private let order = AppStorage(wrappedValue: "", "order") // expect: saved by SwiftUI

    var body: some View {
        Text(verbatim: appearance + tab)
            .defaultAppStorage(kept) // expect: saved by SwiftUI
    }
}
