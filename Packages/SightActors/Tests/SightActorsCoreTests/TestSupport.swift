// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import Testing

/// Coding helpers shared by the tests. Records cross XPC and are stored, so each is tried as JSON and as a
/// binary property list.
enum Coding {
    static func throughJSON<Value: Codable>(_ value: Value) throws -> Value {
        try JSONDecoder().decode(Value.self, from: JSONEncoder().encode(value))
    }

    /// A property list cannot hold a bare value at the top, so the value travels inside an array.
    static func throughPropertyList<Value: Codable>(_ value: Value) throws -> Value {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let decoded = try PropertyListDecoder().decode([Value].self, from: encoder.encode([value]))
        return try #require(decoded.first)
    }

    /// The value as a JSON object, so a test can look at its shape or take a field out.
    static func object(_ value: some Encodable) throws -> [String: Any] {
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(value))
        return try #require(object as? [String: Any])
    }

    static func decode<Value: Decodable>(_: Value.Type, from object: [String: Any]) throws -> Value {
        try JSONDecoder().decode(Value.self, from: JSONSerialization.data(withJSONObject: object))
    }
}

/// Records shaped like the ones each planned provider reports. The names and paths are made up; nothing
/// here was observed on a real machine.
enum Sample {
    static let seen = Date(timeIntervalSince1970: 1_796_000_000)
    static let parent = ProcessKey(pid: 4000, startMicroseconds: 1_795_990_000_000_000)
    static let pathText = "/Applications/Example.app/Contents/MacOS/example-helper"
    static let folderText = "/Volumes/Projects/example"

    /// A process of the logged-in account, as the sampling scanner reports it.
    static let ownProcess = ObservedProcess(
        key: ProcessKey(pid: 4242, startMicroseconds: 1_795_999_000_000_000),
        source: .sampling,
        parent: .known(parent),
        ownerUserID: .known(501),
        executablePath: .known(ObservedString(pathText)),
        name: .known(ObservedString("example-helper")),
        signing: .known(
            SigningIdentity(
                signingIdentifier: ObservedString("com.example.helper"),
                teamIdentifier: ObservedString("EXAMPLE123"),
                isPlatformBinary: false,
                isAdHoc: false,
                validity: .anchoredToApple
            )
        ),
        workingDirectory: .known(ObservedString(folderText)),
        responsible: .unknown(.notCovered),
        firstSeen: seen,
        lastSeen: seen.addingTimeInterval(5),
        exit: nil
    )

    /// A process of another account, as the sampling scanner reports it: no working directory.
    static let systemProcess = ObservedProcess(
        key: ProcessKey(pid: 310, startMicroseconds: 1_795_000_000_000_000),
        source: .sampling,
        parent: .known(ProcessKey(pid: 1, startMicroseconds: 1_794_999_000_000_000)),
        ownerUserID: .known(0),
        executablePath: .known(ObservedString("/usr/libexec/example-daemon")),
        name: .known(ObservedString("example-daemon")),
        signing: .known(
            SigningIdentity(
                signingIdentifier: ObservedString("com.example.daemon"),
                teamIdentifier: nil,
                isPlatformBinary: true,
                isAdHoc: false,
                validity: .anchoredToApple
            )
        ),
        workingDirectory: .unknown(.notCovered),
        responsible: .unknown(.notCovered),
        firstSeen: seen,
        lastSeen: seen,
        exit: ProcessExit(time: seen.addingTimeInterval(60), isExact: false)
    )

    static let gap = ObservationGap(from: seen, to: seen.addingTimeInterval(90), reason: .notRunning)!

    /// The person's process as the sampling scanner ends it: found gone at a later pass.
    static let ownProcessExited = exited(ownProcess, at: seen.addingTimeInterval(30), isExact: false)

    /// A process's final record: `process` with its exit, last seen running at the exit if the exit is exact.
    static func exited(_ process: ObservedProcess, at time: Date, isExact: Bool) -> ObservedProcess {
        var record = process
        record.exit = ProcessExit(time: time, isExact: isExact)
        if isExact {
            record.lastSeen = time
        }
        return record
    }
}
