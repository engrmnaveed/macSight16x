// SPDX-License-Identifier: Apache-2.0

@testable import ProbeKit
import Testing

struct ProcessReportTests {
    private func report(of pid: Int32, in system: InventedSystem = Machine.system) -> ProcessReport {
        let listing = ProcessLister(source: system, includesAncestors: false).list(pointedAt: [pid])
        let report = Report(listing, home: HomeFolder(system.homeFolders), includesAncestors: false)
        return report.processes[0]
    }

    @Test func `the home folder is shown as a tilde`() {
        #expect(report(of: Machine.agent).path.value?.text == "~/.example/bin/example-agent")
    }

    @Test func `a path outside the home folder is shown as it is`() {
        #expect(report(of: Machine.node).path.value?.text == "/opt/example/bin/node")
    }

    @Test func `a long path is cut at the limit, after the home folder is replaced, and marked`() {
        var system = Machine.system
        system.processes[Machine.agent]?.path = "/Users/example/" + String(repeating: "a", count: 3000)
        let shown = report(of: Machine.agent, in: system).path.value
        #expect(shown?.isCut == true)
        #expect(shown?.text.unicodeScalars.count == Limits.pathCharacters)
        #expect(shown?.text.hasPrefix("~/aaa") == true)
        #expect(shown?.limit == Limits.pathCharacters)
    }

    @Test func `a long signing identifier and team identifier are cut at their limit and marked`() {
        var system = Machine.system
        system.processes[Machine.agent]?.signing = .team(
            String(repeating: "i", count: 1000),
            team: String(repeating: "t", count: 300)
        )
        let signing = report(of: Machine.agent, in: system).signing.value
        #expect(signing?.identifier?.isCut == true)
        #expect(signing?.identifier?.text.count == Limits.identifierCharacters)
        #expect(signing?.teamIdentifier?.isCut == true)
        #expect(signing?.teamIdentifier?.text.count == Limits.identifierCharacters)
    }

    @Test func `text within its limit is not marked as cut`() {
        let signing = report(of: Machine.agent).signing.value
        #expect(signing?.identifier?.isCut == false)
        #expect(signing?.teamIdentifier?.isCut == false)
    }

    @Test func `an identifier that is absent stays absent`() {
        let signing = report(of: Machine.shell).signing.value
        #expect(signing?.teamIdentifier == nil)
        #expect(signing?.isPlatformBinary == true)
    }

    @Test func `the file name decides whether it is a shell or interpreter`() {
        #expect(report(of: Machine.shell).isShellOrInterpreter == true)
        #expect(report(of: Machine.node).isShellOrInterpreter == true)
        #expect(report(of: Machine.agent).isShellOrInterpreter == false)
    }

    @Test func `a path that was not read leaves the shell question unanswered, not answered no`() {
        let missing = report(of: 99999)
        #expect(missing.path == .notRead(.noSuchProcess))
        #expect(missing.isShellOrInterpreter == nil)
    }

    @Test func `the flags and the check are carried over as read`() {
        let signing = report(of: Machine.fetch).signing.value
        #expect(signing?.isAdHoc == true)
        #expect(signing?.isPlatformBinary == false)
        #expect(signing?.appleAnchor == .validNotAnchored)
    }
}
