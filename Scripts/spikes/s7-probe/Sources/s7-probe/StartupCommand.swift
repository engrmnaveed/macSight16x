// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import ServiceManagement

/// `startup`: startup and background items that can be read without root.
///
/// Reads property lists and folder listings. Never prints argument lists: only the label and
/// the program's path, and those only with `--detail`.
enum StartupCommand {
    static func run(_ options: Options) {
        let home = NSHomeDirectory()
        let folders: [(label: String, path: String)] = [
            ("~/Library/LaunchAgents (this user)", home + "/Library/LaunchAgents"),
            ("/Library/LaunchAgents (all users)", "/Library/LaunchAgents"),
            ("/Library/LaunchDaemons (root)", "/Library/LaunchDaemons"),
            ("/System/Library/LaunchAgents (macOS)", "/System/Library/LaunchAgents"),
            ("/System/Library/LaunchDaemons (macOS)", "/System/Library/LaunchDaemons"),
        ]
        var detail: [String] = []
        for folder in folders {
            inspectLaunchFolder(label: folder.label, path: folder.path, detail: &detail)
        }
        inspectBundledItems(home: home)
        inspectBackgroundItemStore()
        if options.has("detail") {
            Out.section("Detail (machine-specific; do not paste into public documents)")
            detail.forEach { print("  \($0)") }
        }
    }

    private static func inspectLaunchFolder(label: String, path: String, detail: inout [String]) {
        Out.section(label)
        let manager = FileManager.default
        guard let names = try? manager.contentsOfDirectory(atPath: path) else {
            Out.row("list the folder", manager.fileExists(atPath: path) ? "refused" : "folder does not exist")
            return
        }
        let lists = names.filter { $0.hasSuffix(".plist") }
        var readable = 0
        var parsed = 0
        var keys = Tally<String>()
        var thirdParty = 0
        var statuses = Tally<String>()
        for name in lists {
            let file = URL(fileURLWithPath: path).appendingPathComponent(name)
            if !path.hasPrefix("/System/") { statuses.add(statusName(SMAppService.statusForLegacyPlist(at: file))) }
            guard let data = try? Data(contentsOf: file) else { continue }
            readable += 1
            guard
                let object = try? PropertyListSerialization.propertyList(from: data, format: nil),
                let job = object as? [String: Any]
            else { continue }
            parsed += 1
            for key in ["RunAtLoad", "KeepAlive", "StartInterval", "StartCalendarInterval", "WatchPaths",
                        "MachServices", "Sockets", "AssociatedBundleIdentifiers", "Disabled"]
                where job[key] != nil {
                keys.add(key)
            }
            let jobLabel = job["Label"] as? String ?? ""
            if !jobLabel.hasPrefix("com.apple.") { thirdParty += 1 }
            // Only the program's own path. Further arguments can carry secrets and are not read out.
            let program = job["Program"] as? String ?? (job["ProgramArguments"] as? [String])?.first ?? ""
            detail.append("\(sanitized(jobLabel, limit: 64))  ->  \(sanitized(program, limit: 120))")
        }
        Out.row("property lists", lists.count)
        Out.row("  readable", readable)
        Out.row("  parsed", parsed)
        Out.row("  with a label outside com.apple", thirdParty)
        Out.row("  keys present", keys.summary)
        if !path.hasPrefix("/System/") {
            Out.row("  state (SMAppService.statusForLegacyPlist)", statuses.summary)
        }
    }

    /// The documented status call, asked about property lists that belong to other software.
    private static func statusName(_ status: SMAppService.Status) -> String {
        switch status {
        case .notRegistered: return "not registered"
        case .enabled: return "enabled"
        case .requiresApproval: return "requires approval"
        case .notFound: return "not found"
        @unknown default: return "unknown"
        }
    }

    /// Items that apps carry inside their bundles, the layout `SMAppService` documents.
    private static func inspectBundledItems(home: String) {
        Out.section("Items declared inside app bundles (/Applications, ~/Applications)")
        let manager = FileManager.default
        var apps = 0
        var loginItems = 0
        var agents = 0
        var daemons = 0
        var appsWithAny = 0
        for root in ["/Applications", home + "/Applications"] {
            guard let names = try? manager.contentsOfDirectory(atPath: root) else { continue }
            for name in names where name.hasSuffix(".app") {
                apps += 1
                let library = root + "/" + name + "/Contents/Library"
                let login = (try? manager.contentsOfDirectory(atPath: library + "/LoginItems"))?
                    .filter { $0.hasSuffix(".app") }.count ?? 0
                let agent = (try? manager.contentsOfDirectory(atPath: library + "/LaunchAgents"))?
                    .filter { $0.hasSuffix(".plist") }.count ?? 0
                let daemon = (try? manager.contentsOfDirectory(atPath: library + "/LaunchDaemons"))?
                    .filter { $0.hasSuffix(".plist") }.count ?? 0
                loginItems += login
                agents += agent
                daemons += daemon
                if login + agent + daemon > 0 { appsWithAny += 1 }
            }
        }
        Out.row("apps looked at", apps)
        Out.row("apps that carry at least one item", appsWithAny)
        Out.row("  login item helpers", loginItems)
        Out.row("  launch agents", agents)
        Out.row("  launch daemons", daemons)
        Out.note("Declared, not necessarily switched on. Whether each is enabled is in the store below.")
    }

    /// The system's record of which background items are enabled (System Settings, Login Items).
    private static func inspectBackgroundItemStore() {
        Out.section("Background item store (/private/var/db/com.apple.backgroundtaskmanagement)")
        let folder = "/private/var/db/com.apple.backgroundtaskmanagement"
        guard let directory = opendir(folder) else {
            Out.row("list the folder", errnoName(errno))
            return
        }
        var files: [String] = []
        while let entry = readdir(directory) {
            let name = string(fromCArray: entry.pointee.d_name)
            if name != ".", name != ".." { files.append(name) }
        }
        closedir(directory)
        Out.row("list the folder", "allowed, \(files.count) entries")
        var outcomes = Tally<String>()
        for name in files {
            let descriptor = open(folder + "/" + name, O_RDONLY)
            if descriptor >= 0 {
                close(descriptor)
                outcomes.add("opens")
            } else {
                outcomes.add(errnoName(errno))
            }
        }
        Out.row("open each entry for reading", outcomes.summary)
    }
}
