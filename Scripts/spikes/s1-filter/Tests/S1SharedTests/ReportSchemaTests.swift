// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import S1Shared
import Testing

/// A report holds numbers, Booleans and fixed cases only. These tests fail if a field of any other kind, text above
/// all, is added to anything a report holds, and if the JSON a report is written as holds any text but a case name.
struct ReportSchemaTests {
    /// The names of every fixed enumeration a report may hold. Adding an enumeration to the schema means adding it
    /// here; until then the JSON test fails on its names.
    static let caseNames: Set<String> = Set(
        [
            Scenario.allCases.map(\.rawValue),
            HostEventKind.allCases.map(\.rawValue),
            ErrorDomainKind.allCases.map(\.rawValue),
            SettingsOutcome.allCases.map(\.rawValue),
            PeerCheck.allCases.map(\.rawValue),
            ProbeLocation.allCases.map(\.rawValue),
            PathBucket.allCases.map(\.rawValue),
            Direction.allCases.map(\.rawValue),
            Family.allCases.map(\.rawValue),
            Transport.allCases.map(\.rawValue),
            AddressClass.allCases.map(\.rawValue),
            PortClass.allCases.map(\.rawValue),
            HostnameShape.allCases.map(\.rawValue),
            NameLength.allCases.map(\.rawValue),
            LabName.allCases.map(\.rawValue),
        ].joined()
    )

    @Test func `every field of a filter snapshot is a number, a Boolean, a fixed case or such a record`() {
        let problems = SchemaWalker.problems(in: Samples.snapshot, named: "FilterSnapshot")
        #expect(problems.isEmpty, "\(problems)")
    }

    @Test func `every field of a host report is a number, a Boolean, a fixed case or such a record`() {
        let problems = SchemaWalker.problems(in: Samples.hostReport, named: "HostReport")
        #expect(problems.isEmpty, "\(problems)")
    }

    @Test func `a snapshot filled from a working filter state passes the same walk`() {
        var state = FilterState(tableBits: 8, batchCapacity: 64)
        state.recordNewFlow(Samples.flow(), began: uptimeNanoseconds())
        var identification = IdentificationState(batchCapacity: 64, cacheCapacity: 8)
        swap(&state.batch, &identification.spare)
        identification.identifySpare(reader: FakeReader())
        var snapshot = Samples.snapshot
        snapshot.fill(from: state)
        snapshot.fill(from: identification)
        let problems = SchemaWalker.problems(in: snapshot, named: "FilterSnapshot")
        #expect(problems.isEmpty, "\(problems)")
    }

    @Test func `the walk catches a text field, a date, raw bytes and a dictionary`() {
        struct Leaky: ReportRecord {
            var count = 1
            var host = "example.com"
            var when = Date(timeIntervalSince1970: 0)
            var bytes = Data([1])
            var byName = ["a": 1]
        }
        let problems = SchemaWalker.problems(in: Leaky(), named: "Leaky")
        #expect(problems.count == 4, "\(problems)")
        #expect(problems.contains { $0.hasPrefix("Leaky.host ") })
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

            static let allCases = [TextTag(text: "safari")]
        }
        struct Tagged: ReportRecord {
            var count = 1
            var tag = TextTag(text: "safari")
        }
        let problems = SchemaWalker.problems(in: Tagged(), named: "Tagged")
        #expect(problems.count == 1, "\(problems)")
        #expect(problems.contains { $0.hasPrefix("Tagged.tag ") })
        // The same walk accepts a real enumeration in the same place.
        struct Tagged2: ReportRecord {
            var scenario = Scenario.safari
        }
        #expect(SchemaWalker.problems(in: Tagged2(), named: "Tagged2").isEmpty)
    }

    @Test func `the walk catches an enumeration with a case that carries text`() {
        // A real enumeration, which a check of the kind of type passes, with one case that holds any text it is given.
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

            static let allCases = [Carrying.plain, .named("safari")]
        }
        struct Carried: ReportRecord {
            var count = 1
            var tag = Carrying.named("safari")
        }
        struct CarriedLater: ReportRecord {
            var count = 1
            /// The sample holds the case with no text; the enumeration has another that does.
            var tag = Carrying.plain
        }
        // The same, but its list of cases leaves out the one that holds text, and the sample holds it.
        enum Omitting: ReportEnum {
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

            static let allCases = [Omitting.plain]
        }
        struct Omitted: ReportRecord {
            var count = 1
            var tag = Omitting.named("safari")
        }
        let carried = SchemaWalker.problems(in: Carried(), named: "Carried")
        #expect(carried.count == 1, "\(carried)")
        #expect(carried.contains { $0.hasPrefix("Carried.tag ") })
        let later = SchemaWalker.problems(in: CarriedLater(), named: "CarriedLater")
        #expect(later.count == 1, "\(later)")
        #expect(later.contains { $0.hasPrefix("CarriedLater.tag ") })
        let omitted = SchemaWalker.problems(in: Omitted(), named: "Omitted")
        #expect(omitted.count == 1, "\(omitted)")
        #expect(omitted.contains { $0.hasPrefix("Omitted.tag ") })
    }

    @Test func `the JSON of a report holds no text but case names`() throws {
        for data in try [JSONEncoder().encode(Samples.hostReport), JSONEncoder().encode(Samples.snapshot)] {
            let object = try JSONSerialization.jsonObject(with: data)
            let texts = SchemaWalker.strings(in: object)
            #expect(!texts.isEmpty)
            let unknown = Set(texts).subtracting(Self.caseNames)
            #expect(unknown.isEmpty, "\(unknown.sorted())")
        }
    }

    @Test func `a report reads back as it was written`() throws {
        let report = Samples.hostReport
        let decoded = try JSONDecoder().decode(HostReport.self, from: JSONEncoder().encode(report))
        #expect(decoded == report)
    }
}

/// Walks a value by reflection and lists every field that is not a number, a Boolean, a fixed case or a record of
/// those. Every optional in the value walked must be set and every array non-empty, so that nothing escapes the walk.
enum SchemaWalker {
    static func problems(in value: Any, named name: String) -> [String] {
        var found: [String] = []
        walk(value, path: name, into: &found)
        return found
    }

    /// Whether a value is a leaf a report may hold (a number, a Boolean, a fixed case), and nothing to walk into. A
    /// fixed case is a case of a real enumeration with no payload on any of its cases: a struct that conforms to
    /// `ReportEnum` can carry any text, and so can a case of an enumeration that has an associated value.
    private static func isAllowedLeaf(_ value: Any) -> Bool {
        if value is Bool || value is Int || value is Int32 || value is Int64 || value is UInt32 || value is UInt64 {
            return true
        }
        guard let fixed = value as? any ReportEnum else {
            return false
        }
        return carriesNothing(fixed)
    }

    /// Whether a value and every case of its type are cases of an enumeration that carry nothing.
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
            for child in mirror.children {
                walk(child.value, path: path + "." + (child.label ?? "?"), into: &found)
            }
        default:
            found.append("\(path) is a \(type(of: value)), which a report may not hold")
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
