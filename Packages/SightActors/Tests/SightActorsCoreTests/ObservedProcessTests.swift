// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import Testing

struct ObservedProcessTests {
    @Test(arguments: [Sample.ownProcess, Sample.systemProcess])
    func `a process survives coding unchanged`(process: ObservedProcess) throws {
        #expect(try Coding.throughJSON(process) == process)
        #expect(try Coding.throughPropertyList(process) == process)
    }

    @Test func `another account's process has no working directory to read`() {
        #expect(Sample.systemProcess.workingDirectory == .unknown(.notCovered))
        #expect(Sample.systemProcess.workingDirectory != .known(ObservedString("")))
        if case .known = Sample.systemProcess.workingDirectory {
            Issue.record("a working directory was read from a provider that has none")
        }
    }

    @Test func `an unknown fact is coded as a reason, with no text in it`() throws {
        let object = try Coding.object(Sample.systemProcess)
        let folder = try #require(object["workingDirectory"] as? [String: Any])
        #expect(Set(folder.keys) == ["unknown"])
        #expect(folder["unknown"] as? String == "notCovered")
    }

    @Test(arguments: [
        "parent", "ownerUserID", "executablePath", "name", "signing", "workingDirectory", "responsible",
    ])
    func `a record with a fact left out does not decode`(field: String) throws {
        var object = try Coding.object(Sample.ownProcess)
        #expect(object.removeValue(forKey: field) != nil)
        #expect(throws: DecodingError.self) {
            try Coding.decode(ObservedProcess.self, from: object)
        }
    }

    @Test func `a signature with no team has no team identifier, which is not the same as not knowing`() throws {
        guard case let .known(signing) = Sample.systemProcess.signing else {
            Issue.record("the signature should be known")
            return
        }
        #expect(signing.teamIdentifier == nil)
        #expect(signing.isPlatformBinary)
        #expect(try Coding.throughJSON(signing) == signing)
        #expect(try Coding.throughPropertyList(signing) == signing)
    }

    @Test func `that nobody signed a program is known, and is no signature with an empty identifier`() throws {
        var process = Sample.ownProcess
        process.signing = .known(.ofNobody)
        #expect(try Coding.throughJSON(process) == process)
        #expect(try Coding.throughPropertyList(process) == process)
        var empty = SigningIdentity.ofNobody
        empty.signingIdentifier = ObservedString("")
        #expect(empty != .ofNobody)
        #expect(!SigningIdentity.ofNobody.isPartOfMacOS)
    }

    @Test func `a running process has no exit, and an exit says whether its time is exact`() throws {
        #expect(Sample.ownProcess.exit == nil)
        #expect(try Coding.object(Sample.ownProcess)["exit"] == nil)
        #expect(Sample.systemProcess.exit == ProcessExit(time: Sample.seen.addingTimeInterval(60), isExact: false))
    }

    @Test func `printing a process never shows its path, name, folder or signing identifiers`() {
        var dumped = ""
        dump(Sample.ownProcess, to: &dumped)
        let printed = ["\(Sample.ownProcess)", String(reflecting: Sample.ownProcess), dumped]
        let observed = [Sample.pathText, "example-helper", Sample.folderText, "com.example.helper", "EXAMPLE123"]
        for output in printed {
            for text in observed {
                #expect(!output.contains(text))
            }
        }
    }
}
