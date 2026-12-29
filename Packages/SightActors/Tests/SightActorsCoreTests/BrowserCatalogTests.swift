// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import Testing

/// Reading a list of browsers: what a sound file gives, and what refuses it. Every name and identifier is made up.
@Suite("Reading a list of browsers")
struct BrowserCatalogTests {
    private static func file(
        schema: JSONValue = 1,
        kind: JSONValue = "browsers",
        browsers: JSONValue = [entry()]
    ) -> JSONValue {
        ["schema": schema, "kind": kind, "sequence": 3, "updated": "2026-12-29", "browsers": browsers]
    }

    private static func entry(
        name: JSONValue = "Example Web",
        kind: JSONValue = "browser",
        programs: JSONValue = [signed()]
    ) -> JSONValue {
        ["name": name, "kind": kind, "programs": programs]
    }

    private static func signed(
        team: JSONValue = "EXAMPLEWEB",
        id: JSONValue = "com.example.web",
        files: JSONValue = ["Example Web"]
    ) -> JSONValue {
        ["kind": "codeSignature", "teamId": team, "signingId": id, "files": files]
    }

    private static func ofMacOS(id: JSONValue = "com.example.web-part") -> JSONValue {
        ["kind": "partOfMacOS", "signingId": id, "files": ["web-part"]]
    }

    private static func refusal(_ file: JSONValue) -> RegistryRefusal? {
        do throws(RegistryRefusal) {
            _ = try BrowserCatalog(decoding: file.bytes)
            return nil
        } catch {
            return error
        }
    }

    private static func withProgram(_ program: JSONValue) -> JSONValue {
        file(browsers: [entry(programs: [program])])
    }

    @Test func `a file reads to exactly what it states`() throws {
        let helper = Self.signed(id: "com.example.web.helper", files: ["Web Helper", "Web Helper (Renderer)"])
        let catalog = try BrowserCatalog(decoding: Self.file(browsers: [
            Self.entry(programs: [Self.signed(), helper]),
            Self.entry(name: "Example Pages", kind: "webViews", programs: [Self.ofMacOS()]),
        ]).bytes)

        #expect(catalog.sequence == 3)
        #expect((catalog.updated.year, catalog.updated.month, catalog.updated.day) == (2026, 12, 29))
        #expect(catalog.entries.map(\.name.untrusted) == ["Example Web", "Example Pages"])
        #expect(catalog.entries.map(\.kind) == [.browser, .webViews])
        let programs = catalog.entries.flatMap(\.programs)
        #expect(programs.map { $0.team?.untrusted } == ["EXAMPLEWEB", "EXAMPLEWEB", nil])
        #expect(programs.map(\.signingIdentifier.untrusted) == [
            "com.example.web", "com.example.web.helper", "com.example.web-part",
        ])
        #expect(programs.map { $0.fileNames.map(\.untrusted) } == [
            ["Example Web"], ["Web Helper", "Web Helper (Renderer)"], ["web-part"],
        ])
    }

    static let faults: [FaultCase] = [
        FaultCase("a newer schema", file(schema: 2), .newerSchema),
        FaultCase("a registry of agents", File.file(), .unknownField),
        FaultCase("another kind of file", file(kind: "agents"), .wrongFileKind),
        FaultCase("a field the schema does not define", file().with([("vendor", "x")]), .unknownField),
        FaultCase("no list", file().with(without: ["browsers"]), .missingField),
        FaultCase("too many entries", file(browsers: .array(Array(repeating: entry(), count: 257))), .tooManyEntries),
        FaultCase(
            "one name twice", file(browsers: [entry(), entry(programs: [signed(id: "com.example.b")])]), .repeatedName
        ),
        FaultCase("a name with nothing to see", file(browsers: [entry(name: "\u{200B}")]), .badDisplayText),
        FaultCase("a kind of entry that is none", file(browsers: [entry(kind: "app")]), .unknownValue),
        FaultCase("an entry with a path", file(browsers: [entry().with([("path", "/")])]), .unknownField),
        FaultCase("no program", file(browsers: [entry(programs: [])]), .badRuleCount),
        FaultCase(
            "nine programs",
            file(browsers: [entry(programs: .array((0 ..< 9).map { signed(id: .string("com.example.\($0)")) }))]),
            .badRuleCount
        ),
        FaultCase(
            "one signature in two entries", file(browsers: [entry(), entry(name: "Example Other")]), .repeatedSignature
        ),
        FaultCase("a team still to be read", withProgram(signed(team: "VERIFY")), .placeholder),
        FaultCase("a team of nine characters", withProgram(signed(team: "EXAMPLEWE")), .badTeam),
        FaultCase("a team in small letters", withProgram(signed(team: "exampleweb")), .badTeam),
        FaultCase("a team of null", withProgram(signed(team: .null)), .wrongType),
        FaultCase("no team", withProgram(signed().with(without: ["teamId"])), .missingField),
        FaultCase("macOS's own with a team", withProgram(ofMacOS().with([("teamId", "EXAMPLEWEB")])), .unknownField),
        FaultCase("a program known by its place", withProgram(File.path()), .unknownValue),
        FaultCase("an identifier with a space", withProgram(signed(id: "com.example web")), .badSigningIdentifier),
        FaultCase("an empty identifier", withProgram(signed(id: "")), .badSigningIdentifier),
        FaultCase("no file name", withProgram(signed(files: [])), .badRuleCount),
        FaultCase("a file name that is a path", withProgram(signed(files: ["bin/web"])), .badPath),
        FaultCase("a file name as a number", withProgram(signed(files: [7])), .wrongType),
        FaultCase("an interpreter's file name", withProgram(signed(files: ["python3.13"])), .interpreter),
        FaultCase(
            "another maker's program for the web pages of other apps",
            file(browsers: [entry(kind: "webViews")]), .unknownValue
        ),
    ]

    @Test(arguments: faults)
    func `a file with one thing wrong is refused whole, for that`(_ fault: FaultCase) {
        #expect(Self.refusal(Self.file()) == nil)
        #expect(Self.refusal(fault.file) == fault.refusal)
    }

    @Test func `a file over the size limit is refused before it is read`() {
        let bytes = [UInt8](repeating: 0xFF, count: RegistryLimits.fileBytes + 1)

        #expect(throws: RegistryRefusal.tooLarge) { try BrowserCatalog(decoding: bytes) }
    }
}
