// SPDX-License-Identifier: Apache-2.0

import S3Shared

/// Walks a filled report and says what in it is not a 64-bit number, a Boolean, a fixed case, or a record or list of
/// those, and which fields are named after something a report may not hold.
package enum ReportWalk {
    /// The words a field's name may not end with.
    private static let refusedWords: Set<String> = [
        "name", "names", "path", "address", "addresses", "port", "ports", "process", "processes", "pid", "host", "text",
        "uuid", "identifier",
    ]

    /// The last word of a name written like this one: `lastWord` gives "word".
    private static func lastWord(of name: String) -> String {
        let start = name.lastIndex { $0.isUppercase } ?? name.startIndex
        return name[start...].lowercased()
    }

    package static func problems(in report: some ReportRecord) -> [String] {
        var found: [String] = []
        walk(report, path: "report", into: &found)
        return found
    }

    private static func walk(_ value: Any, path: String, into found: inout [String]) {
        if value is Bool || value is Int64 || value is UInt64 {
            return
        }
        if let fixed = value as? any ReportEnum {
            found += carriesNothing(fixed) ? [] : ["\(path) has a case that carries a value"]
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
            for child in mirror.children {
                walk(child.value, path: path + "[]", into: &found)
            }
        case .struct where value is any ReportRecord:
            let fields = mirror.children.map { (name: $0.label ?? "?", value: $0.value) }
            found += fields.filter { refusedWords.contains(lastWord(of: $0.name)) }.map {
                "\(path).\($0.name) is named after what a report may not hold"
            }
            for field in fields {
                walk(field.value, path: path + "." + field.name, into: &found)
            }
        default:
            found.append("\(path) is a \(type(of: value)), which a report may not hold")
        }
    }

    private static func carriesNothing<Fixed: ReportEnum>(_: Fixed) -> Bool {
        Fixed.allCases.allSatisfy { Mirror(reflecting: $0).children.isEmpty }
    }
}

/// A generator of the same numbers for the same seed (SplitMix64, a public-domain algorithm), so that a failure on
/// random input can be repeated from the seed a test names.
package struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    package init(seed: UInt64) {
        state = seed
    }

    package mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}
