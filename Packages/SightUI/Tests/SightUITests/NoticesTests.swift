// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightUI
import Testing

/// The notices of a copy of Sight (M6-18; docs/engineering/views.md §17.6): both texts or none, whole.
struct NoticesTests {
    @Test func `the files are the two of the repository's root`() throws {
        #expect(Notices.Resource.allCases.map(\.rawValue) == ["NOTICE", "LICENSE"])
        let notice = try String(contentsOf: Self.root.appending(path: "NOTICE"), encoding: .utf8)
        let license = try String(contentsOf: Self.root.appending(path: "LICENSE"), encoding: .utf8)
        let texts = ["NOTICE": notice, "LICENSE": license]
        let notices = try #require(Notices { texts[$0.rawValue] })
        #expect(notices.notice == notice && notice.hasPrefix("16x Sight\n"))
        #expect(notices.license == license && license.contains("Apache License"))
    }

    @Test(arguments: Notices.Resource.allCases, [nil, ""])
    func `with one text missing or empty there are none`(lost: Notices.Resource, instead: String?) {
        #expect(Notices { $0 == lost ? instead : "text" } == nil)
    }

    @Test func `with both texts each is where it belongs`() {
        let notices = Notices { "of \($0.rawValue)" }
        #expect(notices?.notice == "of NOTICE")
        #expect(notices?.license == "of LICENSE")
    }

    private static let root: URL = {
        var url = URL(filePath: #filePath)
        for _ in 0 ..< 5 {
            url.deleteLastPathComponent()
        }
        return url
    }()
}
