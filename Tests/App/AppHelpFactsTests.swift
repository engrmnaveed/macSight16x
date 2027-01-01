// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightPresentation
@testable import SightUI
import Testing

/// The help that this copy of the app gives, with the same setup as Settings.
@MainActor
struct AppHelpFactsTests {
    private let formatter = SightFormatter(
        locale: Locale(identifier: "en_US"), calendar: Calendar(identifier: .gregorian), timeZone: .gmt
    )

    @Test(arguments: [UpdateLimit.builtFromSource, .notInApplications, nil])
    func `the page and General agree on whether this copy can check for updates`(limit: UpdateLimit?) throws {
        let setup = try UpdateSetup(
            launch: .live, running: #require(UpdateRelease(version: "1.0.0", build: "3")),
            hasAddressAndKey: limit != .builtFromSource, isInApplications: limit == nil,
            macOS: #require(UpdateMacOS("26.4.0"))
        )
        let model = UpdateModel(setup: setup, isTold: true, isAutomatic: true, answer: nil)
        let row = model.updateSettings(now: Date(timeIntervalSinceReferenceDate: 0), formatter: formatter)
        let host = setup.hasAddressAndKey ? "updates.example" : nil
        let facts = HelpFacts.ofTheApp(updateHost: host, updateLimit: setup.limit)
        let page = try #require(HelpPages(facts, formatter: formatter).page(.leaves))
        let check = try #require(page.sections.first { $0.heading == "A check for updates" })
        #expect(facts.updates?.host == host)
        #expect(check.blocks.contains(.text(UpdateText.howToTurnChecksOff)) == (row.automatic?.canChange == true))
        #expect(check.blocks.contains(.text(UpdateText.whatACheckSends)) == (row.automatic != nil))
        switch limit {
        case .builtFromSource:
            #expect(row.line == UpdateText.limit(.builtFromSource) && row.automatic == nil)
            let source = try #require(WhatLeaves(.builtFromSource).note)
            #expect(check.blocks == [.text(source)])
        case .notInApplications:
            #expect(row.line == UpdateText.limit(.notInApplications) && row.automatic == nil)
            #expect(check.blocks.first == .text(row.line))
            #expect(!check.blocks.contains(.text(UpdateText.whenTheFirstCheckComes)))
        case nil:
            let automatic = try #require(row.automatic)
            #expect(automatic.canChange && check.blocks.first == .text(automatic.line))
        }
    }

    @Test func `the app has Privacy and data and looks at connections but cannot uninstall yet`() throws {
        let facts = HelpFacts.ofTheApp(updateHost: nil, updateLimit: .builtFromSource)
        #expect(!facts.canUninstall)
        #expect(facts.hasPrivacyAndData)
        #expect(facts.looks?.interval == .seconds(5))
        let page = try #require(HelpPages(facts, formatter: formatter).page(.removing))
        #expect(page.sections.map(\.heading) == ["If you only move the app to the Trash"])
    }
}
