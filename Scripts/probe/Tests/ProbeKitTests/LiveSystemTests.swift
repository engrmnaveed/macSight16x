// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
@testable import ProbeKit
import Testing

/// These read the test runner's own process, and a child this test starts and stops. They assert the shape
/// of what the system says, never a value from this Mac, and keep none of it. They run one at a time, so that
/// the children one starts are not seen by another.
@Suite(.serialized)
struct LiveSystemTests {
    private let system = LiveSystem()
    private let own = getpid()

    /// Starts a process that only waits, runs the body, and stops it.
    private func withChild(_ body: (Process) throws -> Void) throws {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sleep")
        child.arguments = ["60"]
        try child.run()
        defer {
            child.terminate()
            child.waitUntilExit()
        }
        try body(child)
    }

    @Test func `the parent of this process is the one the system names`() {
        #expect(system.parentID(of: own) == .read(getppid()))
    }

    @Test func `the path of this process is absolute`() {
        guard case let .read(path) = system.executablePath(of: own) else {
            Issue.record("the path of this process was not read")
            return
        }
        #expect(path.hasPrefix("/"))
    }

    @Test func `the signature of this process is read, and the check ran to an answer`() {
        guard case let .read(facts) = system.signing(of: own) else {
            Issue.record("the signature of this process was not read")
            return
        }
        if case .couldNotBeChecked = facts.appleAnchor {
            Issue.record("the check against the requirement did not run to an answer")
        }
    }

    @Test func `the home folder is an absolute path`() {
        let folders = system.homeFolders
        #expect(!folders.isEmpty)
        #expect(folders.allSatisfy { $0.hasPrefix("/") && $0.count > 1 })
    }

    @Test func `a child this process started is below it, with a parent, a path and a signature`() throws {
        try withChild { child in
            let pid = child.processIdentifier
            #expect(system.childIDs(of: own).value?.contains(pid) == true)
            #expect(system.parentID(of: pid) == .read(own))
            #expect(system.executablePath(of: pid).value?.hasSuffix("/sleep") == true)
            #expect(system.signing(of: pid).value != nil)
            #expect(system.childIDs(of: pid) == .read([]))
        }
    }

    @Test func `pointing at this process lists the child below it`() throws {
        try withChild { child in
            let lister = ProcessLister(source: system, includesAncestors: false)
            let listing = lister.list(pointedAt: [own])
            #expect(listing.processes.first?.role == .pointedAt)
            #expect(listing.processes.first?.parentIndex == nil)
            let below = listing.processes.filter { $0.path.value?.hasSuffix("/sleep") == true }
            #expect(below.count == 1)
            #expect(below.first?.role == .descendant)
            #expect(below.first?.parentIndex == 1)
            #expect(child.isRunning)
        }
    }

    @Test func `the command prints a report for this process and succeeds`() {
        var output = ""
        var errors = ""
        let status = Command.run(
            arguments: [String(own)],
            source: system,
            output: { output += $0 },
            errors: { errors += $0 }
        )
        #expect(status == Command.succeeded)
        #expect(output.contains("[1] pointed at, parent not listed\n"))
        #expect(errors.isEmpty)
    }

    @Test func `a process that has exited can no longer be read`() throws {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        try child.run()
        child.waitUntilExit()
        let pid = child.processIdentifier
        #expect(system.executablePath(of: pid) == .notRead(.noSuchProcess))
        #expect(system.parentID(of: pid) == .notRead(.noSuchProcess))
        #expect(system.signing(of: pid) == .notRead(.noSuchProcess))
    }
}
