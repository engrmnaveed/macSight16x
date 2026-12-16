// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import S6Shared
import Testing

/// A report holds 64-bit numbers, Booleans and fixed cases only. These tests fail if a field of any other kind (text,
/// bytes, a 32-bit number such as a process number, a date, a dictionary, a type that is not a report record) is added
/// to anything a report holds, if a field's label ends like a path, a name, an identifier, a token or a process number,
/// and if the JSON a report is written as holds any text but a case name.
struct ReportSchemaTests {
    /// Every fixed enumeration a report may hold. Adding an enumeration to the schema means adding it here; until then
    /// the JSON test fails on its names.
    static let enumerations: [any ReportEnum.Type] = [
        ClientRole.self, EventKind.self, PermissionKind.self, ServiceForm.self, SubjectBucket.self, IdentityType.self,
        PermissionChangeType.self, AuthorizationRight.self, AuthorizationReason.self, ProcessBucket.self,
        StartupItemType.self, OwnerBucket.self, FileAccess.self, WatchTarget.self, NewClientOutcome.self,
        SetupStep.self, LabTree.self, HomeFolderState.self, ReportWriteOutcome.self,
    ]

    static var caseNames: Set<String> {
        Set(enumerations.flatMap { names(of: $0) })
    }

    private static func names(of type: (some ReportEnum).Type) -> [String] {
        type.allCases.map(\.rawValue)
    }

    @Test func `every field of a full report is a 64-bit number, a Boolean, a fixed case or such a record`() {
        let problems = SchemaWalker.problems(in: Samples.report, named: "S6Report")
        #expect(problems.isEmpty, "\(problems)")
    }

    @Test func `a report made from a working state passes the same walk`() throws {
        let state = try SpikeStateTests.busyState()
        var report = state.report(ReportContext())
        // Fields a short run leaves empty are filled from the full sample, so that the walk sees inside them too.
        report.permissionChanges = Samples.permissionChanges
        report.startupItems = Samples.startupItems
        report.run = Samples.run
        report.clients = report.clients.map { record in
            var record = record
            record.firstMessage = record.firstMessage ?? ClockRecord()
            return record
        }
        let problems = SchemaWalker.problems(in: report, named: "S6Report")
        #expect(problems.isEmpty, "\(problems)")
    }

    @Test func `the walk catches text, bytes, 32-bit and machine-sized numbers, a date and a dictionary`() {
        struct Leaky: ReportRecord {
            var count: UInt64 = 1
            var site = "example.com"
            var bytes = Data([1])
            var widened: [UInt8] = [1]
            var number: Int32 = 501
            var machineSized = 1
            var when = Date(timeIntervalSince1970: 0)
            var byKind = ["a": UInt64(1)]
        }
        let problems = SchemaWalker.problems(in: Leaky(), named: "Leaky")
        #expect(problems.count == 7, "\(problems)")
        #expect(problems.contains { $0.hasPrefix("Leaky.site ") })
        #expect(problems.contains { $0.hasPrefix("Leaky.number ") })
    }

    @Test func `the walk catches a process key, our identifiers and a home folder`() throws {
        let problems = SchemaWalker.problems(in: Holding(), named: "Holding")
        #expect(problems == ["Holding.who is a ProcessKey, which a report may not hold"])
        #expect(try !SchemaWalker.problems(in: Samples.own(), named: "own").isEmpty)
        #expect(try !SchemaWalker.problems(in: Samples.home(), named: "home").isEmpty)
    }

    @Test(arguments: ["pid", "parentPid", "executablePath", "processName", "auditToken", "team", "signingID", "uid"])
    func `the walk catches a number whose label says what it would hold`(label: String) {
        #expect(SchemaWalker.labelProblem(label) != nil)
    }

    @Test(arguments: ["count", "withSigningIdentity", "teamSigned", "minute", "identityType", "opens", "lost"])
    func `the walk passes the labels the schema uses`(label: String) {
        #expect(SchemaWalker.labelProblem(label) == nil)
    }

    @Test func `the walk catches a struct that conforms to ReportEnum and carries text`() {
        // Not an enumeration: it carries any text it is given, set here to a name that is a case in another type.
        struct TextTag: ReportEnum {
            var rawValue: String
            init?(rawValue: String) {
                self.rawValue = rawValue
            }

            init(text: String) {
                rawValue = text
            }

            static let allCases = [TextTag(text: "processStart")]
            static let ordered = allCases
        }
        struct Tagged: ReportRecord {
            var count: UInt64 = 1
            var tag = TextTag(text: "processStart")
        }
        let problems = SchemaWalker.problems(in: Tagged(), named: "Tagged")
        #expect(problems.count == 1, "\(problems)")
        #expect(problems.contains { $0.hasPrefix("Tagged.tag ") })
    }

    @Test func `the walk catches an enumeration with a case that carries text`() {
        enum Carrying: ReportEnum {
            case plain
            case named(String)

            var rawValue: String {
                switch self {
                case .plain: "plain"
                case let .named(text): text
                }
            }

            init?(rawValue: String) {
                self = rawValue == "plain" ? .plain : .named(rawValue)
            }

            static let allCases = [Carrying.plain, .named("fork")]
            static let ordered = allCases
        }
        struct Carried: ReportRecord {
            var count: UInt64 = 1
            /// The sample holds the case with no text; the enumeration has another that does.
            var tag = Carrying.plain
        }
        let problems = SchemaWalker.problems(in: Carried(), named: "Carried")
        #expect(problems.count == 1, "\(problems)")
    }

    @Test func `the JSON of a report holds no text but case names`() throws {
        let object = try JSONSerialization.jsonObject(with: Data(ReportFile.bytes(of: Samples.report)))
        let texts = SchemaWalker.strings(in: object)
        #expect(!texts.isEmpty)
        let unknown = Set(texts).subtracting(Self.caseNames)
        #expect(unknown.isEmpty, "\(unknown.sorted())")
    }

    @Test func `the client warms up exactly the enumerations a report holds`() {
        let warmed = ReportEnumerations.all.map { String(describing: $0) }
        #expect(warmed.sorted() == Self.enumerations.map { String(describing: $0) }.sorted())
        #expect(Set(warmed).count == warmed.count)
    }

    @Test func `every enumeration's ordered list is its list of cases`() {
        func check(_ type: (some ReportEnum).Type) -> Bool {
            type.ordered == Array(type.allCases) && Set(type.allCases.map(\.rawValue)).count == type.allCases.count
        }
        for type in Self.enumerations {
            let holds = check(type)
            #expect(holds, "\(type)")
        }
    }

    @Test func `a report reads back as it was written`() throws {
        let report = Samples.report
        let decoded = try JSONDecoder().decode(S6Report.self, from: Data(ReportFile.bytes(of: report)))
        #expect(decoded == report)
    }
}

/// A record that holds a process key. A process key cannot be encoded, so the encoding leaves it out; the walk still
/// sees it.
private struct Holding: ReportRecord {
    var count: UInt64 = 1
    var who = ProcessKey(pid: 1, version: 2)

    enum CodingKeys: CodingKey {
        case count
    }
}

/// Walks a value by reflection and lists every field that is not a 64-bit number, a Boolean, a fixed case or a record
/// of those, and every label that says what a field would hold. Every optional in the value walked must be set and
/// every array non-empty, so that nothing escapes the walk.
enum SchemaWalker {
    /// The endings of a label, in lower case, that name what a report may not hold.
    static let refusedEndings = [
        "pid", "path", "name", "token", "team", "identifier", "id", "uid", "user", "bundle", "hash", "url", "address",
        "host",
    ]

    static func problems(in value: Any, named name: String) -> [String] {
        var found: [String] = []
        walk(value, path: name, into: &found)
        return found
    }

    static func labelProblem(_ label: String) -> String? {
        let lower = label.lowercased()
        guard let ending = refusedEndings.first(where: { lower.hasSuffix($0) }) else {
            return nil
        }
        return "the label \(label) ends in \(ending)"
    }

    /// Whether a value is a leaf a report may hold. A fixed case is a case of a real enumeration with no payload on
    /// any of its cases: a struct that conforms to `ReportEnum` can carry any text, and so can a case of an
    /// enumeration that has an associated value.
    private static func isAllowedLeaf(_ value: Any) -> Bool {
        if value is Bool || value is Int64 || value is UInt64 {
            return true
        }
        guard let fixed = value as? any ReportEnum else {
            return false
        }
        return carriesNothing(fixed)
    }

    private static func carriesNothing<E: ReportEnum>(_ value: E) -> Bool {
        func plainCase(_ value: Any) -> Bool {
            let mirror = Mirror(reflecting: value)
            return mirror.displayStyle == .enum && mirror.children.isEmpty
        }
        return plainCase(value) && E.allCases.allSatisfy { plainCase($0) }
    }

    private static func walk(_ value: Any, path: String, into found: inout [String]) {
        if isAllowedLeaf(value) {
            return
        }
        if value is String || value is Substring || value is Character {
            found.append("\(path) is text")
            return
        }
        let mirror = Mirror(reflecting: value)
        switch mirror.displayStyle {
        case .optional:
            guard let child = mirror.children.first else {
                found.append("\(path) is nil in the sample: set it, so the walk can see inside")
                return
            }
            walk(child.value, path: path, into: &found)
        case .collection:
            if mirror.children.isEmpty {
                found.append("\(path) is empty in the sample: fill it, so the walk can see inside")
            }
            for (index, child) in mirror.children.enumerated() {
                walk(child.value, path: "\(path)[\(index)]", into: &found)
            }
        case .struct where value is any ReportRecord:
            walkRecord(mirror, path: path, into: &found)
        default:
            found.append("\(path) is a \(type(of: value)), which a report may not hold")
        }
    }

    private static func walkRecord(_ mirror: Mirror, path: String, into found: inout [String]) {
        for child in mirror.children {
            let label = child.label ?? "?"
            if let problem = labelProblem(label) {
                found.append("\(path).\(label): \(problem)")
            }
            walk(child.value, path: path + "." + label, into: &found)
        }
    }

    /// Every string value in a decoded JSON object, keys excluded.
    static func strings(in object: Any) -> [String] {
        switch object {
        case let text as String:
            [text]
        case let array as [Any]:
            array.flatMap { strings(in: $0) }
        case let dictionary as [String: Any]:
            dictionary.values.flatMap { strings(in: $0) }
        default:
            []
        }
    }
}
