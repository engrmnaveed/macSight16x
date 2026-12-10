// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import ProbeKit
import Testing

struct JSONRendererTests {
    private func render(
        _ pids: [Int32],
        in system: InventedSystem = Machine.system,
        ancestors: Bool = false
    ) -> String {
        let listing = ProcessLister(source: system, includesAncestors: ancestors).list(pointedAt: pids)
        return JSONRenderer.render(Report(listing, home: HomeFolder(system.homeFolders), includesAncestors: ancestors))
    }

    private func parse(_ text: String) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    }

    private func processes(_ document: [String: Any]) throws -> [[String: Any]] {
        try #require(document["processes"] as? [[String: Any]])
    }

    @Test func `a small report, character for character`() {
        let expected = """
        {
          "format": 1,
          "requirement": "anchor apple generic",
          "limits": {
            "pathCharacters": 1024,
            "identifierCharacters": 256,
            "processes": 256,
            "linksAbove": 32
          },
          "ancestorsRequested": false,
          "complete": true,
          "processes": [
            {
              "index": 1,
              "parentIndex": null,
              "role": "pointedAt",
              "path": "/opt/example/bin/node",
              "signingIdentifier": "com.example.node",
              "teamIdentifier": "EXAMPLETM2",
              "platformBinary": false,
              "adHocSigned": false,
              "appleAnchor": "validAndAnchored",
              "appleAnchorStatus": null,
              "shellOrInterpreter": true,
              "cut": [],
              "notRead": {}
            },
            {
              "index": 2,
              "parentIndex": 1,
              "role": "descendant",
              "path": "/opt/example/bin/fetch",
              "signingIdentifier": "fetch-5555",
              "teamIdentifier": null,
              "platformBinary": false,
              "adHocSigned": true,
              "appleAnchor": "validNotAnchored",
              "appleAnchorStatus": null,
              "shellOrInterpreter": false,
              "cut": [],
              "notRead": {}
            }
          ]
        }

        """
        #expect(render([Machine.node]) == expected)
    }

    @Test func `the document is valid json with the processes in order`() throws {
        let document = try parse(render([Machine.agent], ancestors: true))
        let list = try processes(document)
        #expect(list.count == 7)
        #expect(list.map { $0["index"] as? Int } == Array(1 ... 7))
        #expect(document["ancestorsRequested"] as? Bool == true)
        #expect(list[0]["parentIndex"] is NSNull)
        #expect(list[3]["parentIndex"] as? Int == 3)
        #expect(list.map { $0["role"] as? String } == [
            "ancestor", "ancestor", "ancestor", "pointedAt", "descendant", "descendant", "descendant",
        ])
    }

    @Test func `a cut field is named in the cut list, and text reads back as the cut text`() throws {
        var system = Machine.system
        system.processes[Machine.agent]?.path = "/opt/example/" + String(repeating: "a", count: 2000)
        system.processes[Machine.agent]?.signing = .team(String(repeating: "i", count: 300), team: "EXAMPLETM1")
        let list = try processes(parse(render([Machine.agent], in: system)))
        #expect((list[0]["cut"] as? [String]) == ["path", "signingIdentifier"])
        #expect((list[0]["path"] as? String)?.count == Limits.pathCharacters)
        #expect((list[0]["signingIdentifier"] as? String)?.count == Limits.identifierCharacters)
        #expect((list[1]["cut"] as? [String]) == [])
    }

    @Test func `hostile text is escaped and reads back as the text that was read`() throws {
        var system = Machine.system
        let path = "/opt/example/\u{1B}[2J\u{202E}\u{85}\"\\\n"
        system.processes[Machine.agent]?.path = path
        let text = render([Machine.agent], in: system)
        let raw = text.unicodeScalars.filter { $0 != "\n" && Escaping.needsEscape($0) }
        #expect(raw.isEmpty)
        let list = try processes(parse(text))
        #expect(list[0]["path"] as? String == path)
    }

    @Test func `what could not be read is null, and the reason is in the not read object`() throws {
        var system = Machine.system
        system.childrenNotRead[Machine.agent] = .notPermitted
        let list = try processes(parse(render([99999, Machine.agent], in: system)))
        let missing = list[0]
        #expect(missing["path"] is NSNull)
        #expect(missing["signingIdentifier"] is NSNull)
        #expect(missing["platformBinary"] is NSNull)
        #expect(missing["shellOrInterpreter"] is NSNull)
        #expect(missing["appleAnchor"] as? String == "notRead")
        let reasons = try #require(missing["notRead"] as? [String: String])
        #expect(reasons == ["path": "no such process", "signature": "no such process"])
        let agent = list[1]
        #expect((agent["notRead"] as? [String: String]) == ["descendants": "not permitted"])
        #expect(agent["platformBinary"] as? Bool == false)
    }

    @Test func `a status is given as a number when the check failed or did not run`() throws {
        var system = Machine.system
        system.processes[Machine.agent]?.signing = SigningFacts(
            identifier: "com.example.agent",
            teamIdentifier: nil,
            isPlatformBinary: false,
            isAdHoc: false,
            appleAnchor: .invalid(status: -67062)
        )
        system.processes[Machine.node]?.signing = SigningFacts(
            identifier: "com.example.node",
            teamIdentifier: nil,
            isPlatformBinary: false,
            isAdHoc: false,
            appleAnchor: .couldNotBeChecked(status: nil)
        )
        let list = try processes(parse(render([Machine.agent], in: system)))
        #expect(list[0]["appleAnchor"] as? String == "invalid")
        #expect(list[0]["appleAnchorStatus"] as? Int == -67062)
        #expect(list[1]["appleAnchor"] as? String == "couldNotBeChecked")
        #expect(list[1]["appleAnchorStatus"] is NSNull)
    }

    @Test func `the document says when a limit kept processes out`() throws {
        let listing = ProcessLister(source: Machine.system, includesAncestors: false, processLimit: 2)
            .list(pointedAt: [Machine.agent])
        let report = Report(listing, home: HomeFolder([]), includesAncestors: false)
        let document = try parse(JSONRenderer.render(report))
        #expect(document["complete"] as? Bool == false)
        #expect(try processes(document).count == 2)
    }

    @Test func `the home folder is replaced in json too`() {
        let text = render([Machine.agent])
        #expect(text.contains("\"path\": \"~/.example/bin/example-agent\""))
        #expect(!text.contains("/Users/example"))
    }
}
