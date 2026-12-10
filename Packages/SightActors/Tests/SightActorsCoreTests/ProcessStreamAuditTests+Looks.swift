// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import Testing

/// The order of ancestors within a look, and within a resync, kept and broken.
extension ProcessStreamAuditTests {
    // MARK: - Looks

    @Test func `within one look, a process reported after one of its descendants breaks a rule`() {
        let root = Self.running(Self.root, last: 0)
        let shell = Self.running(Self.shell, parent: Self.root, last: 0)
        let tool = Self.running(Self.tool, parent: Self.shell, last: 0)
        #expect(Self.rules([.appeared(shell), .appeared(root)]) == [.descendantFirst])
        #expect(Self.rules([.appeared(root), .appeared(tool), .appeared(shell)]) == [.descendantFirst])

        // A grandparent's exec after its grandchild's change, with the parent between them only in the table.
        let opening: [ProcessEvent] = [.appeared(root), .appeared(shell), .appeared(tool), .resynchronized]
        let look: [ProcessEvent] = [.changed(Self.execed(tool, last: 5)), .changed(Self.execed(root, last: 5))]
        #expect(Self.rules(opening + look) == [.descendantFirst])
    }

    @Test func `an exec reported after the children it started breaks a rule`() {
        let shell = Self.running(Self.shell, last: 0)
        let child = Self.running(Self.tool, parent: Self.shell, first: 5, last: 5)
        #expect(Self.rules([.appeared(shell), .resynchronized, .changed(Self.execed(shell, last: 5)), .appeared(child)])
            .isEmpty)
        #expect(Self.rules([
            .appeared(shell),
            .resynchronized,
            .appeared(child),
            .changed(Self.execed(shell, last: 5)),
        ]) == [
            .descendantFirst,
        ])
    }

    @Test func `within one look a parent's exit comes before its child's`() {
        let shell = Self.running(Self.shell, last: 0)
        let tool = Self.running(Self.tool, parent: Self.shell, last: 0)
        let opening: [ProcessEvent] = [.appeared(shell), .appeared(tool), .resynchronized]
        #expect(Self.rules(opening + [.exited(Self.gone(shell, at: 5)), .exited(Self.gone(tool, at: 5))]).isEmpty)
        #expect(Self.rules(opening + [.exited(Self.gone(tool, at: 5)), .exited(Self.gone(shell, at: 5))]) == [
            .descendantFirst,
        ])
    }

    @Test func `the order of ancestors holds within a look, not across looks or a gap`() {
        let child = Self.running(Self.tool, parent: Self.shell, last: 0)
        let parentLater = Self.running(Self.shell, first: 5, last: 5)
        #expect(Self.rules([.resynchronized, .appeared(child), .appeared(parentLater)]).isEmpty)
        let afterGap = Self.running(Self.shell, first: 0, last: 0)
        #expect(Self.rules([.resynchronized, .appeared(child), Self.gap(0, 0), .appeared(afterGap)]).isEmpty)
    }

    @Test func `a provider with exact times has no looks: events that share a moment are not ordered by ancestry`() {
        let shell = Self.running(Self.shell, last: 0)
        let tool = Self.running(Self.tool, parent: Self.shell, last: 0)
        let exact: [ProcessEvent] = [
            .appeared(Self.exact(shell)), .appeared(Self.exact(tool)), .resynchronized,
            .exited(Self.exact(Self.gone(tool, at: 5))), .exited(Self.exact(Self.gone(shell, at: 5))),
        ]
        #expect(Self.rules(exact, .demo).isEmpty)
        let sampled: [ProcessEvent] = [
            .appeared(shell), .appeared(tool), .resynchronized, .exited(Self.gone(tool, at: 5)),
            .exited(Self.gone(shell, at: 5)),
        ]
        #expect(Self.rules(sampled) == [.descendantFirst])
    }

    @Test func `a resync reports ancestors first, for a provider with exact times too`() {
        let shell = Self.exact(Self.running(Self.shell, last: 0))
        let tool = Self.exact(Self.running(Self.tool, parent: Self.shell, last: 0))
        let held: [ProcessEvent] = [.appeared(shell), .appeared(tool), .resynchronized, Self.fellBehind(0, 10)]
        #expect(Self.rules(held + [.appeared(shell), .appeared(tool), .resynchronized], .demo).isEmpty)
        #expect(Self.rules(held + [.appeared(tool), .appeared(shell), .resynchronized], .demo) == [.descendantFirst])
    }

    @Test func `in a resync a parent's exit comes before its child's report: all of it in ancestor order`() {
        let shell = Self.running(Self.shell, last: 0)
        let tool = Self.running(Self.tool, parent: Self.shell, last: 0)
        let held: [ProcessEvent] = [.appeared(shell), .appeared(tool), .resynchronized, Self.fellBehind(0, 10)]
        let exit = ProcessEvent.exited(Self.gone(shell, at: 5))
        let report = ProcessEvent.appeared(Self.running(Self.tool, parent: Self.shell, last: 10))
        #expect(Self.rules(held + [exit, report, .resynchronized]).isEmpty)
        #expect(Self.rules(held + [report, exit, .resynchronized]) == [.descendantFirst])
    }

    @Test func `an opening lists ancestors first, for a provider with exact times too`() {
        let shell = Self.exact(Self.running(Self.shell, last: 0))
        let tool = Self.exact(Self.running(Self.tool, parent: Self.shell, last: 0))
        #expect(Self.rules([.appeared(shell), .appeared(tool), .resynchronized], .demo).isEmpty)
        #expect(Self.rules([.appeared(tool), .appeared(shell), .resynchronized], .demo) == [.descendantFirst])
        // The whole opening is ordered so, whatever its moments; what appears after its marker is not.
        let later = Self.exact(Self.running(Self.shell, last: 3))
        #expect(Self.rules([.appeared(tool), .appeared(later), .resynchronized], .demo) == [.descendantFirst])
        #expect(Self.rules([.appeared(tool), .resynchronized, .appeared(later)], .demo).isEmpty)
        let gone = ProcessEvent.exited(Self.exact(Self.gone(tool, at: 0)))
        #expect(Self.rules([.appeared(tool), .resynchronized, gone, .appeared(shell)], .demo).isEmpty)
        // For a provider that looks at intervals too.
        let sampledTool = Self.running(Self.tool, parent: Self.shell, last: 0)
        #expect(Self.rules([.appeared(sampledTool), .appeared(Self.running(Self.shell, last: 0)), .resynchronized])
            == [.descendantFirst])
    }

    @Test func `the audit follows a fixed number of parent links, so a deep chain costs it no more per event`() {
        let limit = ProcessStreamAudit.ancestorLimit
        let depth = limit + 2
        let chain = (0 ... depth).map { index in
            Self.running(
                Self.key(Int32(1000 + index), started: Int64(index)),
                parent: index == 0 ? nil : Self.key(Int32(999 + index), started: Int64(index - 1)),
                last: 0
            )
        }
        let opening = chain.map { ProcessEvent.appeared($0) } + [.resynchronized]
        #expect(Self.rules(opening).isEmpty)
        // The deepest process changes, then an ancestor in the same look.
        let deepest = Self.execed(chain[depth], last: 5)
        let withinLimit = Self.execed(chain[depth - limit], last: 5)
        let pastLimit = Self.execed(chain[depth - limit - 1], last: 5)
        #expect(Self.rules(opening + [.changed(deepest), .changed(withinLimit)]) == [.descendantFirst])
        #expect(Self.rules(opening + [.changed(deepest), .changed(pastLimit)]).isEmpty)

        // One change at the bottom of the chain in each of a thousand looks.
        var looks = opening
        var bottom = chain[depth]
        for look in 1 ... 1000 {
            bottom = Self.execed(bottom, last: TimeInterval(look))
            bottom.name = .known(ObservedString("example-tool-\(look)"))
            looks.append(.changed(bottom))
        }
        #expect(Self.rules(looks).isEmpty)
    }
}
