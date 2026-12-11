// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import Testing

// The order of one moment's events: the table lets exits go for their time only when a later moment begins, and leaves
// a parent that a drop at the limit, or a record naming another parent, leaves unnamed to the next moment. So no order
// of one moment's events changes what the table holds.

extension ProcessTableStateTests {
    /// P runs from 0 and exits at 1; at 62, past its minute, a child that names it (first reported now, as a provider
    /// that held it back would) and another process appear, in either order.
    static func lateChildAtOneMoment(childFirst: Bool) -> (table: ProcessTableState, released: [[ProcessKey]]) {
        var table = ProcessTableState()
        let parent = Self.running(Self.shell, last: 0)
        table.apply(.appeared(parent))
        table.apply(.exited(Self.gone(parent, at: 1)))
        let child = Self.running(Self.tool, parent: Self.shell, last: 62)
        let other = Self.running(Self.key(400, started: 4), last: 62)
        let moment: [ProcessEvent] = childFirst ? [.appeared(child), .appeared(other)] :
            [.appeared(other), .appeared(child)]
        let released = moment.map { table.apply($0) }
        return (table, released)
    }

    @Test func `the order of one moment's events does not decide whether an exit past its time is kept`() {
        let childFirst = Self.lateChildAtOneMoment(childFirst: true)
        let otherFirst = Self.lateChildAtOneMoment(childFirst: false)

        #expect(childFirst.table == otherFirst.table)
        // Its time was up when the moment began, before either event: it goes at the moment's first event.
        #expect(childFirst.released == [[Self.shell], []])
        #expect(otherFirst.released == [[Self.shell], []])
        #expect(childFirst.table.process(Self.shell) == nil)
        #expect(childFirst.table.isRunning(Self.tool))
    }

    @Test func `nothing is let go for its time inside a moment, only when a later one begins`() {
        var table = ProcessTableState(keptAfterExit: .zero)
        let tool = Self.running(Self.tool, last: 0)
        table.apply(.appeared(tool))
        // Kept no time at all, it still stays for the rest of the moment it exited at.
        #expect(table.apply(.exited(Self.gone(tool, at: 5))).isEmpty)
        #expect(table.apply(.appeared(Self.running(Self.root, last: 5))).isEmpty)
        #expect(table.process(Self.tool) != nil)
        #expect(table.apply(.appeared(Self.running(Self.key(400, started: 4), last: 6))) == [Self.tool])
    }

    /// A parent and its child, both exited and past their time, kept because the child's own running child names it;
    /// then, at one moment, two exits push the table over its limit while a new child of the parent appears.
    static func dropAtTheLimit(childFirst: Bool, withLateChild: Bool = true) -> ProcessTableState {
        var table = ProcessTableState(exitedLimit: 3, keptAfterExit: .seconds(10))
        let parent = Self.running(Self.root, last: 0)
        let child = Self.running(Self.shell, parent: Self.root, last: 0)
        let grandchild = Self.running(Self.tool, parent: Self.shell, last: 0)
        let first = Self.running(Self.key(400, started: 4), last: 0)
        let second = Self.running(Self.key(500, started: 5), last: 0)
        for process in [parent, child, grandchild, first, second] {
            table.apply(.appeared(process))
        }
        table.apply(.exited(Self.gone(child, at: 30)))
        table.apply(.exited(Self.gone(parent, at: 40)))
        // Both are past their time when this moment begins, and kept: each is named.
        table.apply(Self.gap(40, 60))
        let late = Self.running(Self.key(600, started: 6), parent: Self.root, last: 70)
        let named = withLateChild ? [ProcessEvent.appeared(late)] : []
        let moment: [ProcessEvent] = [.exited(Self.gone(first, at: 70)), .exited(Self.gone(second, at: 70))]
        for event in childFirst ? named + moment : moment + named {
            table.apply(event)
        }
        return table
    }

    @Test func `a drop at the limit leaves a parent it unnames to the next moment, whatever the order of its events`() {
        let childFirst = Self.dropAtTheLimit(childFirst: true)
        var otherFirst = Self.dropAtTheLimit(childFirst: false)

        // The child's exit came first and is dropped; the new child names the parent, whichever came first.
        #expect(childFirst == otherFirst)
        #expect(otherFirst.process(Self.shell) == nil)
        #expect(otherFirst.process(Self.root) != nil)
        #expect(otherFirst.exitsDroppedAtLimit == 1)
        #expect(otherFirst.apply(Self.gap(70, 75)).isEmpty)
        #expect(otherFirst.process(Self.root) != nil)

        // With nothing naming it, the parent stays for the rest of the moment, and goes when the next one begins.
        var alone = Self.dropAtTheLimit(childFirst: false, withLateChild: false)
        #expect(alone.process(Self.root) != nil)
        #expect(alone.apply(Self.gap(70, 75)) == [Self.root])
    }

    @Test func `a parent held past its time that its child stops naming goes when the next moment begins`() {
        var table = ProcessTableState(keptAfterExit: .seconds(10))
        let shell = Self.running(Self.shell, last: 0)
        let tool = Self.running(Self.tool, parent: Self.shell, last: 0)
        table.apply(.appeared(shell))
        table.apply(.appeared(tool))
        table.apply(.exited(Self.gone(shell, at: 1)))
        #expect(table.apply(Self.gap(1, 20)).isEmpty)
        // A record of the child that names another parent leaves the shell with nothing naming it.
        #expect(table.apply(.changed(Self.running(Self.tool, parent: Tree.launchd, last: 30))).isEmpty)
        #expect(table.process(Self.shell) != nil)
        #expect(table.apply(Self.gap(30, 31)) == [Self.shell])
    }

    @Test func `an exit added to what the owner holds while it waits, unnamed, for the next moment is kept`() {
        var table = ProcessTableState()
        let shell = Self.running(Self.shell, last: 0)
        let tool = Self.running(Self.tool, parent: Self.shell, last: 0)
        table.apply(.appeared(shell))
        table.apply(.appeared(tool))
        table.apply(.exited(Self.gone(shell, at: 5)))
        // At 70 s the shell's minute is up, but the running tool names it: it is held past its time.
        var named = tool
        named.lastSeen = Self.at(70)
        #expect(table.apply(.changed(named)).isEmpty)
        #expect(table.process(Self.shell) != nil)
        // In the same moment the tool's record stops naming it: it waits, unnamed, for the next moment.
        var unnamed = named
        unnamed.parent = .unknown(.notReported)
        #expect(table.apply(.changed(unnamed)).isEmpty)
        // The owner adds the shell to what it holds, then the next moment begins.
        #expect(table.holdToo([Self.shell]).isEmpty)
        var later = unnamed
        later.lastSeen = Self.at(75)
        #expect(table.apply(.changed(later)).isEmpty)
        #expect(table.process(Self.shell) != nil, "an exit the owner holds is kept")
        // Saying it all again without the shell lets it go.
        #expect(table.hold([]) == [Self.shell])
    }
}
