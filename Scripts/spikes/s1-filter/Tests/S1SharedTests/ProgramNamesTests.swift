// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import S1Shared
import Testing

/// Which programs the `chrome` bucket's flows came from (piece E2): the last component of a path in that bucket, cut to
/// 32 bytes, at most 16 names, counted by flow and process in the pass, and written into a report within fixed limits.
/// The names here are made up.
struct ProgramNamesTests {
    /// The name of the program at a path given as text.
    static func name(atPath path: String) -> ProgramName {
        Array(path.utf8).withUnsafeBufferPointer { ProgramName.of($0) }
    }

    /// A program name of these bytes, as if it were the last component of a path.
    static func name(_ text: String) -> ProgramName {
        name(atPath: "/Applications/Example.app/Contents/MacOS/" + text)
    }

    @Test func `a program's name is the last component of its path, cut to 32 bytes`() {
        let helper = Self.name(atPath: "/Applications/Google Chrome.app/Contents/Frameworks/Example Helper")
        #expect(helper.held == Array("Example Helper".utf8))
        #expect(!helper.cut)
        let exact = Self.name(String(repeating: "x", count: 32))
        #expect(exact.count == 32)
        #expect(!exact.cut)
        let long = Self.name(String(repeating: "y", count: 33))
        #expect(long.count == 32)
        #expect(long.cut)
        #expect(Self.name(atPath: "no-slash").held == Array("no-slash".utf8))
        #expect(Self.name(atPath: "/ends/with/").held.isEmpty)
        #expect(Self.name(atPath: "").held.isEmpty)
        // Equal only when the same bytes, cut alike.
        #expect(Self.name("A") == Self.name("A"))
        #expect(Self.name("A") != Self.name("B"))
        #expect(Self.name(String(repeating: "z", count: 32)) != Self.name(String(repeating: "z", count: 40)))
    }

    /// A path, the bucket it falls in, and the name the reader takes from it, if any.
    struct PathRow {
        let path: String
        let bucket: PathBucket
        let named: String?
    }

    @Test func `the reader names a program only for a path in the chrome bucket`() {
        let chrome = "/Applications/Google Chrome.app/Contents/"
        let paths = [
            PathRow(path: chrome + "MacOS/Google Chrome", bucket: .chrome, named: "Google Chrome"),
            PathRow(path: chrome + "Frameworks/X.framework/Helpers/Updater", bucket: .chrome, named: "Updater"),
            PathRow(path: "/usr/bin/curl", bucket: .curl, named: nil),
            PathRow(path: "/Applications/Safari.app/Contents/MacOS/Safari", bucket: .safari, named: nil),
            PathRow(path: "/opt/example/bin/tool", bucket: .other, named: nil),
        ]
        for row in paths {
            var bytes = Array(row.path.utf8) + [UInt8](repeating: 0x41, count: 8)
            let read = bytes.withUnsafeMutableBufferPointer { buffer in
                ProcessReader.classify(buffer, written: Int32(row.path.utf8.count), error: 0)
            }
            let wanted = row.named.map { Array($0.utf8) }
            guard case let .classified(found, program) = read else {
                Issue.record("\(row.path) was not classified")
                continue
            }
            #expect(found.bucket == row.bucket, "\(row.path)")
            #expect(found.program == .unnamed, "\(row.path)")
            #expect(program?.held == wanted, "\(row.path)")
        }
    }

    @Test func `the table gives each name one slot, keeps 16, and counts flows and processes under each`() {
        var names = ProgramNames()
        let otherBucket = names.slot(for: Self.name("A"), in: .curl)
        let noName = names.slot(for: nil, in: .chrome)
        let first = names.slot(for: Self.name("A"), in: .chrome)
        let again = names.slot(for: Self.name("A"), in: .chrome)
        #expect(otherBucket == .unnamed)
        #expect(noName == .unnamed)
        #expect(first == .at(0))
        #expect(again == first)
        for index in 1 ..< ProgramNames.capacity {
            let slot = names.slot(for: Self.name("P\(index)"), in: .chrome)
            #expect(slot == .at(index))
        }
        let full = names.slot(for: Self.name("one too many"), in: .chrome)
        #expect(full == .noRoom)
        #expect(names.used == 16)
        names.count(first, newProcess: true)
        names.count(first, newProcess: false)
        names.count(.noRoom, newProcess: true)
        names.count(.unnamed, newProcess: false)
        let report = names.report
        #expect(report.named.count == 16)
        #expect(report.named[0].name.text == "A")
        #expect(report.named[0].flows == 2)
        #expect(report.named[0].processes == 1)
        #expect(report.flowsNotNamed == 2)
        #expect(report.processesNotNamed == 1)
        // A reset sets the counts back to zero and keeps the names, which the caches' classes point to.
        names.resetCounters()
        #expect(names.report.named.count == 16)
        #expect(names.report.named.allSatisfy { $0.flows == 0 && $0.processes == 0 })
        #expect(names.report.flowsNotNamed == 0)
        let afterReset = names.slot(for: Self.name("A"), in: .chrome)
        #expect(afterReset == first)
    }

    @Test func `a confirmed chrome process carries its name's slot into both caches, and the pass counts by it`() {
        let harness = Harness()
        let reader = FakeReader()
        let helper = TokenFacts(pid: 41, pidVersion: 1)
        let updater = TokenFacts(pid: 42, pidVersion: 1)
        for (process, text) in [(helper, "Example Helper"), (updater, "Example Updater")] {
            reader.starts[process.pid] = .read(ProcessStart(seconds: 1, microseconds: 2))
            reader.paths[process.pid] = .classified(PathClass(bucket: .chrome), program: Self.name(text))
        }
        func flow(_ key: UInt64, _ process: TokenFacts) -> NewFlow {
            Samples.flow(key: FlowKey(high: key, low: key), app: .present(process), process: .present(process))
        }
        _ = harness.handle(flow(1, helper))
        _ = harness.handle(flow(2, updater))
        harness.readQueued(reader)
        // A later flow of the helper is answered at flow time, with its name's slot.
        let later = harness.handle(flow(3, helper))
        guard case let .cached(found)? = later.app else {
            Issue.record("the helper's second flow missed the cache")
            return
        }
        #expect(found.program == .at(0))
        harness.pass(reader)
        let report = harness.identification.withLock { $0.programs.report }
        #expect(report.named.map(\.name.text) == ["Example Helper", "Example Updater"])
        #expect(report.named.map(\.flows) == [2, 1])
        #expect(report.named.map(\.processes) == [1, 1])
        let chrome = harness.identification.withLock { $0.buckets[PathBucket.chrome.index] }
        #expect(chrome.flows == 3)
        #expect(chrome.bucketAtFlowTime == 1)
    }

    @Test(arguments: [
        ("Example Helper (Renderer)", "Example Helper (Renderer)"),
        ("a/b\\c\"d", "a?b?c?d"),
        ("tab\there", "tab?here"),
        ("caf\u{E9}", "caf??"),
        ("x+y_z-1.0", "x+y_z-1.0"),
        (String(repeating: "n", count: 40), String(repeating: "n", count: 32)),
    ])
    func `a report holds a name within 32 bytes of a fixed set, however it was written`(text: String, kept: String) {
        let name = ObservedName(Array(text.utf8))
        #expect(name.text == kept)
        #expect(SchemaWalker.withinLimits(name.text))
    }

    @Test func `a name read back from a report is held to the same limits`() throws {
        let written = Data(#"["\u0000ab/\u001bc", "plain"]"#.utf8)
        let read = try JSONDecoder().decode([ObservedName].self, from: written)
        #expect(read.map(\.text) == ["?ab??c", "plain"])
        let long = Data(("[\"" + String(repeating: "q", count: 100) + "\"]").utf8)
        #expect(try JSONDecoder().decode([ObservedName].self, from: long).first?.text.utf8.count == 32)
        let encoded = try JSONEncoder().encode(ObservedName(Array("Example".utf8)))
        #expect(String(bytes: encoded, encoding: .utf8) == #""Example""#)
    }
}
