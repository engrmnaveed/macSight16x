// SPDX-License-Identifier: Apache-2.0

import Testing

/// How the changes of the lists are counted: which is in force, what is read for them, and what is said of a hold
/// (docs/engineering/architecture.md §17.5).
@Suite(.timeLimit(.minutes(5)))
struct LiveChangesTests {
    // MARK: What is said of a hold

    @Test func `nothing is owed before the first change, and a change is owed until it is in force`() {
        var changes = LiveChanges<String>()
        #expect(!changes.isOwed)
        #expect(changes.oneMore() == 1)
        #expect(changes.isOwed)
        #expect(changes.hold == nil, "its first try is still to come")
        changes.areInForce(upTo: 1)
        #expect(!changes.isOwed)
    }

    @Test func `a hold is one for long after ten tries, and the next one begins anew`() {
        var changes = LiveChanges<String>()
        _ = changes.oneMore()
        for _ in 1 ... 9 {
            changes.tryFailed()
            #expect(changes.hold == .forLists)
        }
        changes.tryFailed()
        #expect(changes.hold == .forListsSinceLong)
        changes.areInForce(upTo: 1)
        #expect(changes.hold == nil)
        _ = changes.oneMore()
        changes.tryFailed()
        #expect(changes.hold == .forLists)
    }

    /// Nothing is stored yet, so the pages must not hear that everything is.
    @Test func `a hold lasts while a later change is owed, whatever became of an earlier one`() {
        var changes = LiveChanges<String>()
        _ = changes.oneMore()
        for _ in 1 ... 10 {
            changes.tryFailed()
        }
        _ = changes.oneMore()
        changes.areInForce(upTo: 1)
        #expect(changes.isInForce(1))
        #expect(!changes.isInForce(2))
        #expect(changes.isOwed)
        #expect(changes.hold == .forListsSinceLong)
    }

    // MARK: What is read

    @Test func `no third reading is begun while two are under way`() {
        var changes = LiveChanges<String>()
        _ = changes.oneMore()
        #expect(changes.beginReading() == 1)
        #expect(changes.beginReading() == 1)
        #expect(changes.beginReading() == nil)
        changes.readingEnded(1, with: nil)
        #expect(changes.beginReading() == 1)
    }

    /// Two readings can come back in either order.
    @Test func `the lists of an older reading do not take the place of newer ones`() {
        var changes = LiveChanges<String>()
        _ = changes.oneMore()
        _ = changes.beginReading()
        _ = changes.oneMore()
        _ = changes.beginReading()
        changes.readingEnded(2, with: "new")
        changes.readingEnded(1, with: "old")
        let newest = changes.takeLists()
        #expect(newest?.lists == "new")
        #expect(newest?.number == 2)
        #expect(changes.takeLists() == nil, "they are taken once")
    }

    @Test func `lists that came late are read again only where the lists have changed since`() {
        var changes = LiveChanges<String>()
        _ = changes.oneMore()
        _ = changes.beginReading()
        changes.readingEnded(1, with: "late")
        #expect(changes.beginReading() == nil)
        _ = changes.oneMore()
        #expect(changes.beginReading() == 2)
    }

    @Test func `lists that came late are as new as the change that they were read for, and no newer`() {
        var changes = LiveChanges<String>()
        _ = changes.oneMore()
        _ = changes.beginReading()
        _ = changes.oneMore()
        changes.readingEnded(1, with: "late")
        #expect(changes.takeLists()?.number == 1)
    }

    @Test func `lists that are no newer than those in force are not taken`() {
        var changes = LiveChanges<String>()
        _ = changes.oneMore()
        _ = changes.beginReading()
        changes.readingEnded(1, with: "late")
        changes.areInForce(upTo: 1)
        #expect(changes.takeLists() == nil)
    }

    // MARK: Who shares a try

    @Test func `a change that a try was begun with needs none of its own, until it is to be tried again`() {
        var changes = LiveChanges<String>()
        _ = changes.oneMore()
        _ = changes.oneMore()
        #expect(!changes.wasTried(1))
        _ = changes.beginReading()
        #expect(changes.wasTried(1))
        #expect(changes.wasTried(2))
        _ = changes.oneMore()
        #expect(!changes.wasTried(3))
        changes.tryAgain()
        #expect(!changes.wasTried(1))
    }
}
