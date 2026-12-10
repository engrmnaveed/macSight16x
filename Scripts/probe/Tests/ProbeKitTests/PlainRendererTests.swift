// SPDX-License-Identifier: Apache-2.0

@testable import ProbeKit
import Testing

struct PlainRendererTests {
    private func render(
        _ pids: [Int32],
        in system: InventedSystem = Machine.system,
        ancestors: Bool = false
    ) -> String {
        let listing = ProcessLister(source: system, includesAncestors: ancestors).list(pointedAt: pids)
        return PlainRenderer.render(Report(listing, home: HomeFolder(system.homeFolders), includesAncestors: ancestors))
    }

    @Test func `an agent and what it started, character for character`() {
        let expected = """
        probe output, format 1
        requirement checked: anchor apple generic
        Home folder shown as ~. Paths are cut at 1024 characters and identifiers at 256, and a cut is marked.
        Read: executable path and code signature. Not read: arguments, environment, working directory.
        4 processes listed.

        [1] pointed at, parent not listed
            path:                 ~/.example/bin/example-agent
            signing identifier:   com.example.agent
            team identifier:      EXAMPLETM1
            platform binary:      no
            ad hoc signed:        no
            anchor apple generic: valid, anchored to Apple
            shell or interpreter: no

        [2] descendant, parent [1]
            path:                 /opt/example/bin/node
            signing identifier:   com.example.node
            team identifier:      EXAMPLETM2
            platform binary:      no
            ad hoc signed:        no
            anchor apple generic: valid, anchored to Apple
            shell or interpreter: yes

        [3] descendant, parent [2]
            path:                 /opt/example/bin/fetch
            signing identifier:   fetch-5555
            team identifier:      none
            platform binary:      no
            ad hoc signed:        yes
            anchor apple generic: valid, not anchored to Apple
            shell or interpreter: no

        [4] descendant, parent [1]
            path:                 /opt/example/bin/git-example
            signing identifier:   com.example.git
            team identifier:      EXAMPLETM1
            platform binary:      no
            ad hoc signed:        no
            anchor apple generic: valid, anchored to Apple
            shell or interpreter: no

        """
        #expect(render([Machine.agent]) == expected)
    }

    @Test func `a process that was not read says so on every line it could not fill, and never says no`() {
        let text = render([99999])
        let expected = """
        [1] pointed at, parent not listed
            path:                 not read (no such process)
            signing identifier:   not read (no such process)
            team identifier:      not read (no such process)
            platform binary:      not read (no such process)
            ad hoc signed:        not read (no such process)
            anchor apple generic: not read (no such process)
            shell or interpreter: unknown (path not read)

        """
        #expect(text.contains(expected))
        #expect(text.hasPrefix("probe output, format 1\n"))
        #expect(text.contains("1 process listed.\n"))
    }

    @Test func `the chain above is told by the parent of each`() {
        let text = render([Machine.agent], ancestors: true)
        let titles = text.split(separator: "\n").filter { $0.hasPrefix("[") }
        #expect(titles == [
            "[1] ancestor, parent not listed",
            "[2] ancestor, parent [1]",
            "[3] ancestor, parent [2]",
            "[4] pointed at, parent [3]",
            "[5] descendant, parent [4]",
            "[6] descendant, parent [5]",
            "[7] descendant, parent [4]",
        ])
    }

    @Test func `a path over the limit is cut and the cut is marked`() {
        var system = Machine.system
        system.processes[Machine.agent]?.path = "/opt/example/" + String(repeating: "a", count: 2000)
        let text = render([Machine.agent], in: system)
        let line = text.split(separator: "\n").first { $0.hasPrefix("    path:") }
        #expect(line?.hasSuffix(" [cut at 1024 characters]") == true)
        #expect(line?.count == 4 + 22 + 1024 + " [cut at 1024 characters]".count)
    }

    @Test func `an identifier over the limit is cut and the cut is marked`() {
        var system = Machine.system
        system.processes[Machine.agent]?.signing = .team("com.example." + String(repeating: "i", count: 400))
        let text = render([Machine.agent], in: system)
        let line = text.split(separator: "\n").first { $0.hasPrefix("    signing identifier:") }
        #expect(line?.hasSuffix(" [cut at 256 characters]") == true)
    }

    @Test func `text within its limit carries no mark`() {
        #expect(!render([Machine.agent]).contains("[cut at"))
    }

    @Test func `observed text is escaped where it is printed`() {
        var system = Machine.system
        system.processes[Machine.agent]?.path = "/opt/example/a\\b\u{1B}[2J\u{202E}c"
        system.processes[Machine.agent]?.signing = .team("com.example.\u{200B}x", team: "")
        let text = render([Machine.agent], in: system)
        #expect(text.contains("path:                 /opt/example/a\\\\b\\u{1B}[2J\\u{202E}c\n"))
        #expect(text.contains("signing identifier:   com.example.\\u{200B}x\n"))
        #expect(text.contains("team identifier:      (empty)\n"))
    }

    @Test func `the words for each result of the check`() {
        let cases: [(AppleAnchorCheck, String)] = [
            (.validAndAnchored, "valid, anchored to Apple"),
            (.validNotAnchored, "valid, not anchored to Apple"),
            (.invalid(status: -67062), "invalid (status -67062)"),
            (.couldNotBeChecked(status: -67048), "could not be checked (status -67048)"),
            (.couldNotBeChecked(status: nil), "could not be checked"),
        ]
        for (check, words) in cases {
            var system = Machine.system
            system.processes[Machine.agent]?.signing = SigningFacts(
                identifier: "com.example.agent",
                teamIdentifier: nil,
                isPlatformBinary: false,
                isAdHoc: false,
                appleAnchor: check
            )
            #expect(render([Machine.agent], in: system).contains("    anchor apple generic: \(words)\n"))
        }
    }

    @Test func `a process whose children could not be listed says so`() {
        var system = Machine.system
        system.childrenNotRead[Machine.agent] = .notPermitted
        let text = render([Machine.agent], in: system)
        #expect(text.contains("    descendants:          not read (not permitted)\n"))
        #expect(text.contains("1 process listed."))
    }

    @Test func `a report cut by a limit says so`() {
        let listing = ProcessLister(source: Machine.system, includesAncestors: false, processLimit: 2)
            .list(pointedAt: [Machine.agent])
        let report = Report(listing, home: HomeFolder([]), includesAncestors: false)
        let text = PlainRenderer.render(report)
        let note = "Not every process is listed: a limit was reached (256 processes in a report, "
            + "32 links above a process).\n"
        #expect(text.hasSuffix("\n\n" + note))
        #expect(!render([Machine.agent]).contains("Not every process"))
    }

    @Test func `the header states what is read, what is not, and the limits`() {
        let text = render([Machine.agent])
        #expect(text.contains("requirement checked: anchor apple generic\n"))
        #expect(text.contains("Not read: arguments, environment, working directory."))
        #expect(text.contains("Paths are cut at 1024 characters and identifiers at 256"))
    }
}
