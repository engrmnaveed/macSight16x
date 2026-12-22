// SPDX-License-Identifier: Apache-2.0

/// What the test program counts: each expectation, and those that did not hold, by the line of the test they stand on.
struct Checker {
    private(set) var held = 0
    private(set) var failed = 0

    mutating func expect(_ holds: Bool, _ what: String, file: String = #fileID, line: Int = #line) {
        if holds {
            held += 1
        } else {
            failed += 1
            print("FAIL \(file):\(line): \(what)")
        }
    }

    mutating func equal<Value: Equatable>(
        _ found: Value,
        _ expected: Value,
        _ what: String,
        file: String = #fileID,
        line: Int = #line
    ) {
        expect(found == expected, "\(what): \(found), not \(expected)", file: file, line: line)
    }
}
