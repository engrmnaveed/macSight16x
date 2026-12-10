// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// Keeps the rules the probe was built under from being undone by a later edit: documented interfaces only,
/// nothing read about a process beyond what its report shows, nothing but Foundation and system frameworks.
/// It reads the source files of the package and looks at their code, not at their comments.
struct SourceRulesTests {
    private struct SourceFile {
        let name: String
        /// The lines with whole-line comments removed and a trailing comment cut off.
        let code: [String]
    }

    private static func sourceFiles() throws -> [SourceFile] {
        let packageRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let sources = packageRoot.appendingPathComponent("Sources")
        let enumerator = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        var files: [SourceFile] = []
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            let text = try String(contentsOf: url, encoding: .utf8)
            let code = text.split(separator: "\n", omittingEmptySubsequences: false).compactMap { line -> String? in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard !trimmed.hasPrefix("//") else {
                    return nil
                }
                return trimmed.range(of: " //").map { String(trimmed[..<$0.lowerBound]) } ?? trimmed
            }
            files.append(SourceFile(name: url.lastPathComponent, code: code))
        }
        return files
    }

    @Test func `the sources are found`() throws {
        let names = try Self.sourceFiles().map(\.name)
        #expect(names.contains("LiveSystem.swift"))
        #expect(names.contains("main.swift"))
        #expect(names.count > 20)
    }

    /// Each entry is something the probe must never use, with the rule that forbids it.
    private static let forbidden: [(token: String, rule: String)] = [
        ("dlsym", "no undocumented symbol is looked up by name"),
        ("dlopen", "no undocumented library is loaded"),
        ("responsibility_", "the responsible-process call is undocumented (decision 15)"),
        ("sysctl", "a process's arguments and environment are read through it"),
        ("KERN_PROCARGS", "arguments and environment are never read"),
        ("PROC_PIDVNODEPATHINFO", "the working directory is never read"),
        ("PROC_PIDLISTFDS", "open files and sockets are not part of this tool"),
        ("proc_pidfdinfo", "open files and sockets are not part of this tool"),
        ("proc_pid_rusage", "resource use is not part of this tool"),
        ("proc_listallpids", "the probe never lists every process"),
        ("proc_listpids", "the probe never lists every process"),
        ("proc_listpgrppids", "the probe never lists a process group"),
        ("proc_name(", "the name a process gives itself is not used"),
        ("task_for_pid", "no task port is taken"),
        ("task_name_for_pid", "no task port is taken"),
        ("task_info", "no task port is read"),
        ("getenv", "no environment is read"),
        ("setenv", "no environment is changed"),
        ("_NSGetEnviron", "no environment is read"),
        ("ProcessInfo", "no environment or process list is read"),
        ("NSWorkspace", "no list of running applications is read"),
        ("runningApplications", "no list of running applications is read"),
        ("posix_spawn", "the probe starts no process"),
        ("execv", "the probe starts no process"),
        ("Process()", "the probe starts no process"),
        ("popen", "the probe starts no process"),
        ("system(", "the probe starts no process"),
        ("URLSession", "the probe makes no network call"),
        ("NWConnection", "the probe makes no network call"),
        ("ptrace", "no process is traced"),
        ("SMJobBless", "no privilege is asked for"),
        ("AuthorizationCreate", "no privilege is asked for"),
    ]

    @Test(arguments: forbidden)
    func `the code never uses it`(token: String, rule: String) throws {
        let offenders = try Self.sourceFiles().filter { file in file.code.contains { $0.contains(token) } }
        #expect(offenders.isEmpty, "\(token): \(rule)")
    }

    @Test func `proc_pidinfo is only asked for the short form that holds the parent`() throws {
        for file in try Self.sourceFiles() {
            for line in file.code where line.contains("proc_pidinfo(") {
                #expect(line.contains("PROC_PIDT_SHORTBSDINFO"), "\(file.name): \(line)")
            }
        }
    }

    @Test func `a requirement is only ever made from the fixed text`() throws {
        var calls = 0
        for file in try Self.sourceFiles() {
            for line in file.code where line.contains("SecRequirementCreateWithString(") {
                calls += 1
                #expect(line.contains("AppleAnchorCheck.requirementText"), "\(file.name): \(line)")
            }
        }
        #expect(calls == 1)
    }

    @Test func `only Foundation and system frameworks are imported`() throws {
        let allowed: Set = ["Foundation", "Darwin", "Security", "ProbeKit"]
        for file in try Self.sourceFiles() {
            for line in file.code where line.hasPrefix("import ") {
                let module = String(line.dropFirst("import ".count))
                #expect(allowed.contains(module), "\(file.name) imports \(module)")
            }
        }
    }
}
