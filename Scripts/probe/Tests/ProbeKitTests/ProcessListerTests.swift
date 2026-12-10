// SPDX-License-Identifier: Apache-2.0

@testable import ProbeKit
import Testing

struct ProcessListerTests {
    /// The last path component of each process, in listing order.
    private func names(_ listing: Listing) -> [String] {
        listing.processes.map { $0.path.value?.split(separator: "/").last.map(String.init) ?? "(not read)" }
    }

    private func list(
        _ pids: [Int32],
        in system: InventedSystem = Machine.system,
        ancestors: Bool = false,
        processLimit: Int = Limits.processes,
        linksAbove: Int = Limits.linksAbove
    ) -> Listing {
        ProcessLister(
            source: system,
            includesAncestors: ancestors,
            processLimit: processLimit,
            linksAbove: linksAbove
        ).list(pointedAt: pids)
    }

    @Test func `a process and everything below it come in tree order with indexes`() {
        let listing = list([Machine.agent])
        #expect(names(listing) == ["example-agent", "node", "fetch", "git-example"])
        #expect(listing.processes.map(\.index) == [1, 2, 3, 4])
        #expect(listing.processes.map(\.parentIndex) == [nil, 1, 2, 1])
        #expect(listing.processes.map(\.role) == [.pointedAt, .descendant, .descendant, .descendant])
        #expect(listing.isComplete)
        #expect(listing.pointedAtNotFound == 0)
    }

    @Test func `without ancestors nothing above the process and no other process is listed`() {
        let listed = names(list([Machine.agent]))
        for other in ["zsh", "example-terminal", "unrelated-tool", "other", "example-init"] {
            #expect(!listed.contains(other))
        }
    }

    @Test func `with ancestors the chain above comes first, outermost first, and ends at launchd`() {
        let listing = list([Machine.agent], ancestors: true)
        #expect(names(listing) == [
            "example-init", "example-terminal", "zsh", "example-agent", "node", "fetch", "git-example",
        ])
        #expect(listing.processes.map(\.role) == [
            .ancestor, .ancestor, .ancestor, .pointedAt, .descendant, .descendant, .descendant,
        ])
        #expect(listing.processes.map(\.parentIndex) == [nil, 1, 2, 3, 4, 5, 4])
    }

    @Test func `an ancestor is never expanded, so the other processes it started are not listed`() {
        let listed = names(list([Machine.agent], ancestors: true))
        #expect(!listed.contains("unrelated-tool"))
        #expect(!listed.contains("other"))
    }

    @Test func `the same answer comes however the system orders the children`() {
        let first = list([Machine.shell], ancestors: true)
        for _ in 0 ..< 20 {
            #expect(list([Machine.shell], ancestors: true) == first)
        }
        #expect(names(first).suffix(5) == ["unrelated-tool", "example-agent", "node", "fetch", "git-example"])
    }

    @Test func `launchd and the kernel are never a starting point`() {
        let listing = list([Machine.launchd, 0, -3])
        #expect(listing.processes.isEmpty)
        #expect(listing.isComplete)
    }

    @Test func `an id named twice is listed once`() {
        #expect(names(list([Machine.node, Machine.node])) == ["node", "fetch"])
    }

    @Test func `a starting point below another is listed once, as a starting point`() {
        let listing = list([Machine.agent, Machine.fetch])
        #expect(names(listing) == ["example-agent", "node", "fetch", "git-example"])
        #expect(listing.processes.map(\.role) == [.pointedAt, .descendant, .pointedAt, .descendant])
    }

    @Test func `a starting point above another is a starting point, and what is below it is listed`() {
        let listing = list([Machine.agent, Machine.shell], ancestors: true)
        #expect(listing.processes.map(\.role) == [
            .ancestor, .ancestor, .pointedAt, .descendant, .pointedAt, .descendant, .descendant, .descendant,
        ])
        #expect(names(listing).contains("unrelated-tool"))
    }

    @Test func `an ancestor of one starting point that is below another is a descendant, and is expanded`() {
        let listing = list([Machine.agent, Machine.terminal], ancestors: true)
        let byName = Dictionary(uniqueKeysWithValues: zip(names(listing), listing.processes))
        #expect(byName["zsh"]?.role == .descendant)
        #expect(byName["unrelated-tool"]?.role == .descendant)
        #expect(byName["example-terminal"]?.role == .pointedAt)
        #expect(byName["example-init"]?.role == .ancestor)
        #expect(byName["other"] == nil)
    }

    @Test func `two starting points in different trees are listed in the order given`() {
        let listing = list([Machine.elsewhere, Machine.node])
        #expect(names(listing) == ["other", "node", "fetch"])
        #expect(listing.processes.map(\.parentIndex) == [nil, nil, 2])
    }

    @Test func `a parent the system will not name ends the chain there`() {
        var system = Machine.system
        system.parentNotRead[Machine.shell] = .notPermitted
        let listing = list([Machine.agent], in: system, ancestors: true)
        #expect(names(listing).prefix(2) == ["zsh", "example-agent"])
        #expect(listing.processes[0].parentIndex == nil)
    }

    @Test func `a loop in the parent links ends, and loses no process`() {
        let loop = InventedSystem(processes: [
            5001: InventedProcess(parent: 5002, path: "/opt/example/bin/one", signing: .team("com.example.one")),
            5002: InventedProcess(parent: 5001, path: "/opt/example/bin/two", signing: .team("com.example.two")),
        ])
        let listing = list([5001], in: loop, ancestors: true)
        #expect(Set(names(listing)) == ["one", "two"])
        #expect(listing.processes.count == 2)
    }

    @Test func `a process that is its own parent has no parent`() {
        let own = InventedSystem(processes: [
            5001: InventedProcess(parent: 5001, path: "/opt/example/bin/one", signing: .team("com.example.one")),
        ])
        let listing = list([5001], in: own, ancestors: true)
        #expect(names(listing) == ["one"])
        #expect(listing.processes[0].parentIndex == nil)
    }

    @Test func `the report stops at the process limit and says it is not complete`() {
        let listing = list([Machine.agent], processLimit: 3)
        #expect(listing.processes.count == 3)
        #expect(!listing.isComplete)
    }

    @Test func `the report stops after the links limit above a process`() {
        var processes: [Int32: InventedProcess] = [:]
        for step in 0 ..< 10 {
            let pid = Int32(6000 + step)
            let parent: Int32 = step == 0 ? Machine.launchd : pid - 1
            processes[pid] = InventedProcess(parent: parent, path: "/opt/example/bin/p\(step)", signing: .team("x"))
        }
        let chain = InventedSystem(processes: processes)
        let listing = list([6009], in: chain, ancestors: true, linksAbove: 4)
        #expect(listing.processes.count == 5)
        #expect(!listing.isComplete)
        #expect(listing.processes.first?.role == .ancestor)
        #expect(listing.processes.last?.role == .pointedAt)
    }

    @Test func `a process that cannot be found is listed as not read and counted`() {
        let listing = list([99999, Machine.node])
        #expect(listing.pointedAtNotFound == 1)
        #expect(listing.processes[0].path == .notRead(.noSuchProcess))
        #expect(listing.processes[0].signing == .notRead(.noSuchProcess))
        #expect(listing.processes[0].role == .pointedAt)
    }

    @Test func `when the system will not say what is below a process, the listing says so`() {
        var system = Machine.system
        system.childrenNotRead[Machine.agent] = .notPermitted
        let listing = list([Machine.agent], in: system)
        #expect(names(listing) == ["example-agent"])
        #expect(listing.processes[0].descendantsNotRead == .notPermitted)
    }

    @Test func `a path or signature that cannot be read does not stop the others`() {
        var system = Machine.system
        system.processes[Machine.node]?.signing = nil
        let listing = list([Machine.agent], in: system)
        #expect(listing.processes[1].signing == .notRead(.noSuchProcess))
        #expect(listing.processes[2].signing.value?.identifier == "fetch-5555")
    }
}
