// SPDX-License-Identifier: Apache-2.0

import SightExplain
@testable import SightPresentation
import Testing

/// What the first run (M1-16) rests on elsewhere in the product, read from its sources (`ProductSources`).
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

    /// The first screen sends a person to a tab of Settings to delete Sight's record. The tab comes with M6-16. Until
    /// then nothing opens the first run but demo mode, and this is a known issue; once the tab is there the issue is
    /// gone, the test fails and says so, and the plain expectation stays. Only that is known: a folder that is not read
    /// fails the test today, and so does a tab that comes with another name than the one the first screen says.
    @Test func `the place where the record can be deleted is there`() throws {
        let place = "Privacy and data"
        #expect(FirstRunWords(.welcome).notes.last?.hasSuffix("in Settings, under \(place).") == true)
        let files = try ProductSources.files(in: "App", "Packages/SightExplain/Sources", "Packages/SightUI/Sources")
        let names = files.flatMap { $0.text.matches(of: /localized:\s*"(Privacy[^"]*)"/).map { String($0.1) } }
        #expect(names.allSatisfy { $0 == place }, "the tab has another name: \(names)")
        withKnownIssue("Settings has no tab 'Privacy and data' yet (M6-16).") {
            #expect(names.contains(place))
        }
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
