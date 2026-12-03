// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import Testing

struct PubliclyLoggableTests {
    @Test func `numbers, flags and literals may be public`() {
        let types: [Any.Type] = [Bool.self, Int.self, Int32.self, UInt64.self, Double.self, StaticString.self]
        for type in types {
            #expect(type is any PubliclyLoggable.Type, "\(type)")
        }
    }

    @Test func `text types may not be public`() {
        let types: [Any.Type] = [String.self, Substring.self, Character.self, ObservedString.self]
        for type in types {
            #expect(!(type is any PubliclyLoggable.Type), "\(type)")
        }
    }

    /// The compiler is the real check, so this asks it. Line 2 of the probe must build, and each later line must
    /// fail on the overload that refuses text.
    @Test func `observed text cannot be made public at compile time`() throws {
        let probe = #"""
        func probe(log: SightLog, host: ObservedString, count: Int) {
            log.info("\(count, privacy: .public) \(host) \(host.untrusted)")
            log.info("\(host, privacy: .public)")
            log.info("\(host.untrusted, privacy: .public)")
            log.info("\(host.untrusted.dropFirst(), privacy: .public)")
        }
        """#
        let output = try Self.typecheck(probe)
        let errors = Self.errors(in: output, file: "Probe.swift")
        #expect(Set(errors.keys) == [3, 4, 5], "\(output)")
        #expect(errors[3]?.contains("Observed text is never public") == true, "\(output)")
        #expect(errors[4]?.contains("A string may hold observed text") == true, "\(output)")
        #expect(errors[5]?.contains("A string may hold observed text") == true, "\(output)")
    }

    // MARK: - Compiling a probe

    /// This file is `Packages/SightCore/Tests/SightCoreTests/PubliclyLoggableTests.swift`, so dropping three
    /// path components leaves the package folder.
    private static let sourcesURL: URL = {
        var url = URL(filePath: #filePath)
        for _ in 0 ..< 3 {
            url.deleteLastPathComponent()
        }
        return url.appending(path: "Sources/SightCore")
    }()

    /// Type-checks the probe in one module with SightCore's sources and returns the compiler's output.
    private static func typecheck(_ probe: String) throws -> String {
        let folder = FileManager.default.temporaryDirectory.appending(path: "SightCoreProbe-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let probeURL = folder.appending(path: "Probe.swift")
        try probe.write(to: probeURL, atomically: true, encoding: .utf8)

        let sources = try FileManager.default.contentsOfDirectory(at: sourcesURL, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
            .map(\.path)
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/xcrun")
        process.arguments = [
            "swiftc", "-typecheck", "-swift-version", "6", "-parse-as-library",
            "-diagnostic-style", "llvm", "-module-name", "SightCoreProbe",
        ] + sources + [probeURL.path]
        process.environment = ProcessInfo.processInfo.environment.merging(["NO_COLOR": "1"]) { $1 }
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(bytes: data, encoding: .utf8) ?? ""
    }

    /// The compiler's error messages for one file, by line.
    private static func errors(in output: String, file: String) -> [Int: String] {
        var errors: [Int: String] = [:]
        for line in output.split(separator: "\n") {
            guard let fileRange = line.range(of: "/\(file):") else { continue }
            let parts = line[fileRange.upperBound...].split(separator: ":", maxSplits: 3)
            guard parts.count == 4,
                  parts[2].trimmingCharacters(in: .whitespaces) == "error",
                  let number = Int(parts[0])
            else {
                continue
            }
            errors[number, default: ""] += parts[3]
        }
        return errors
    }
}
