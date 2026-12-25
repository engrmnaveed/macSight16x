// SPDX-License-Identifier: Apache-2.0

import SightExplain
@testable import SightPresentation
import SightUI
import Testing

/// What the first run (M1-16) rests on elsewhere in the product, read from its sources (`ProductSources`).
@Suite(.hangCeiling)
struct FirstRunKeySourceTests {
    /// The files outside `FirstRunFlow` that may name the key: the app's one place that reads it at a start and does
    /// what the flow returns. There is none yet; the ticket's third piece, the window, names its file here.
    static let mayNameTheKey: Set<String> = []

    /// The one key that says a person has been through the first run stands in one place.
    ///
    /// The updater asks for updates at once when it is first started, and no setting of its own holds that back. So
    /// this key is all that keeps a check nobody asked for from a person who has not read what one says.
    /// `FirstRunFlowTests` holds when the flow has it kept; this holds that nothing sets it past the flow. A scan finds
    /// the spellings it looks for, not a key put together from pieces: review holds the rest.
    @Test func `nothing but the flow names the key`() throws {
        // The project's file is read too: a launch argument of a scheme can set a key.
        let files = try ProductSources.files() + [ProductSources.file("project.yml")]
        let spelled = files.filter { $0.text.contains("FirstRun.finished") }.map(\.path)
        #expect(spelled == ["Packages/SightPresentation/Sources/SightPresentation/FirstRun/FirstRunFlow.swift"])
        // The flow's own folder alone: another one of that name, such as the window's, is no place for the key.
        let own = "Packages/SightPresentation/Sources/SightPresentation/FirstRun/"
        let named = files.filter { $0.text.contains("FirstRunFlow.key") && !$0.path.hasPrefix(own) }
        #expect(Set(named.map(\.path)) == Self.mayNameTheKey)
    }

    /// The first screen sends a person to a tab of Settings to delete Sight's record. Demo mode has the tab. Live mode
    /// gets it with the piece of M6-16 that deletes. Until then nothing opens the first run but demo mode, and this is
    /// a known issue there. On the day the tab is shown there is no such issue to record, and the test fails and says
    /// so: then the plain expectation stays alone. It is given no condition, since with one it would pass that day
    /// without a word. A tab that comes under another name fails the last line.
    @Test func `the place where the record can be deleted is there`() {
        let place = "Privacy and data"
        #expect(FirstRunWords(.welcome).notes.last?.hasSuffix("in Settings, under \(place).") == true)
        #expect(SettingsTab.shown(isDemo: true).map(\.title).contains(place))
        let live = SettingsTab.shown(isDemo: false).map(\.title)
        withKnownIssue("Live mode's Settings has no tab 'Privacy and data' yet (M6-16).") {
            #expect(live.contains(place))
        }
        #expect(live.filter { $0 != place } == ["General", "Menu bar"])
    }

    /// A folder that is not there, or a name that is no folder of the list, must not pass as one with nothing in it.
    @Test func `every folder is read, each by itself`() throws {
        #expect(ProductSources.folders.count == 10)
        for (folder, least) in ProductSources.folders {
            let files = try ProductSources.files(in: folder)
            #expect(files.count >= least && files.allSatisfy { $0.path.hasPrefix(folder + "/") }, "\(folder)")
        }
        #expect(throws: ProductSources.TooFew.self) { try ProductSources.files(in: "App", "Package/SightUI/Sources") }
    }
}
