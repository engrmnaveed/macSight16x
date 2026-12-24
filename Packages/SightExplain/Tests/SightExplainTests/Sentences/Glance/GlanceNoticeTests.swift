// SPDX-License-Identifier: Apache-2.0

@testable import SightExplain
import Testing

/// What stands in place of the agents in Glance. Where each word comes from is `GlanceWordsSourceTests`'.
struct GlanceNoticeTests {
    @Test func `each says its sentence`() {
        #expect(GlanceNotice.allCases.map(\.text.text) == [
            "Nothing yet. Activity appears here as soon as something on your Mac goes online.",
            "Connections aren't visible yet.",
            "Connections aren't being watched right now.",
            "Sight couldn't read today's connections.",
        ])
    }

    /// Rulings on a sampled day's header, (c) and (e): nothing here says that protection is off, tells the person to
    /// turn something on, or says that all is quiet.
    @Test func `none claims more than that`() {
        for notice in GlanceNotice.allCases {
            for claim in ["rotection", "urn on", "quiet", "every"] {
                #expect(!notice.text.text.contains(claim), "\(notice)")
            }
        }
    }
}
