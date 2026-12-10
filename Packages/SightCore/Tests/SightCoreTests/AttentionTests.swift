// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import Testing

struct AttentionTests {
    let focus = ProcessKey(pid: 4242, startMicroseconds: 1_795_999_000_000_000)

    @Test func `attention says whether someone is watching and which processes matter most`() {
        #expect(Attention.background == Attention(isWatched: false, focus: []))
        let attention = Attention(isWatched: true, focus: [focus])
        #expect(attention != .background)
        #expect(attention.isWatched)
        #expect(attention.focus == [focus])
    }

    @Test func `combined attention asks for everything either asks for, so neither can lower the other`() {
        let other = ProcessKey(pid: 77, startMicroseconds: 1_795_999_100_000_000)
        let watching = Attention(isWatched: true, focus: [focus])
        let quiet = Attention(isWatched: false, focus: [other])
        #expect(watching.combined(with: quiet) == Attention(isWatched: true, focus: [focus, other]))
        #expect(quiet.combined(with: watching) == watching.combined(with: quiet))
        #expect(watching.combined(with: .background) == watching)
        #expect(Attention.background.combined(with: .background) == .background)
    }

    @Test func `attention survives coding unchanged`() throws {
        let attention = Attention(isWatched: true, focus: [focus])
        #expect(try Coding.throughJSON(attention) == attention)
        #expect(try Coding.throughPropertyList(attention) == attention)
        #expect(try Coding.throughJSON(Attention.background) == .background)
    }

    @Test(arguments: ["isWatched", "focus"])
    func `attention with a field left out does not decode`(field: String) throws {
        var object = try Coding.object(Attention(isWatched: true, focus: [focus]))
        #expect(object.removeValue(forKey: field) != nil)
        #expect(throws: DecodingError.self) {
            try Coding.decode(Attention.self, from: object)
        }
    }
}
