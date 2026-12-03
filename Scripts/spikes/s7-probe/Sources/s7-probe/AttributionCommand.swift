// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import Security

/// `attribution`: the inputs the lineage resolver needs, and which of them can be had with no
/// entitlement: executable path, parent, start time, signing identity, audit token, working
/// directory, and the process the system holds responsible.
enum AttributionCommand {
    private typealias ResponsibleFunction = @convention(c) (pid_t) -> pid_t

    /// UNDOCUMENTED. `responsibility_get_pid_responsible_for_pid` is exported by the system
    /// library and declared in no public header. Looked up by name so that the probe still
    /// runs if it disappears. Measured here; not to be adopted without the owner's agreement.
    private static let responsible: ResponsibleFunction? = {
        guard let address = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
        else { return nil }
        return unsafeBitCast(address, to: ResponsibleFunction.self)
    }()

    static func run(_ options: Options) {
        let pids = LibProc.allPIDs()
        var entries: [pid_t: ProcessEntry] = [:]
        var paths: [pid_t: String] = [:]
        var total = Tally<String>()
        var pathOK = Tally<String>()
        var startOK = Tally<String>()
        var sysctlStartOK = Tally<String>()
        var parentOK = Tally<String>()
        var directoryOK = Tally<String>()
        var tokenOK = Tally<String>()
        var signingOK = Tally<String>()
        var signingErrors = Tally<String>()
        var signerKinds = Tally<String>()
        var validity = Tally<String>()
        var signingTimes: [Double] = []

        for pid in pids {
            let entry = LibProc.entry(pid)
            entries[pid] = entry
            let owner = entry.owner.rawValue
            total.add(owner)
            if let path = LibProc.path(pid) {
                paths[pid] = path
                pathOK.add(owner)
            }
            if entry.parent != nil { parentOK.add(owner) }
            if entry.startSeconds != nil { startOK.add(owner) }
            if LibProc.startSecondsFromSysctl(pid) != nil { sysctlStartOK.add(owner) }
            if LibProc.canReadWorkingDirectory(pid) { directoryOK.add(owner) }
            if auditToken(pid) != nil { tokenOK.add(owner) }

            let start = monotonicSeconds()
            let signing = signingIdentity(pid)
            signingTimes.append(monotonicSeconds() - start)
            switch signing {
            case .success(let identity):
                signingOK.add(owner)
                signerKinds.add(identity.kind)
                validity.add(identity.valid ? "valid" : "not valid")
            case .failure(let error):
                signingErrors.add("\(owner): \(error.name)")
            }
        }

        Out.section("Inputs readable per process, by owner (documented interfaces)")
        print("  input                              " + OwnerClass.allCases
            .filter { total[$0.rawValue] > 0 }
            .map { $0.rawValue.padding(toLength: 16, withPad: " ", startingAt: 0) }.joined())
        func line(_ label: String, _ tally: Tally<String>) {
            let cells = OwnerClass.allCases.filter { total[$0.rawValue] > 0 }.map { owner -> String in
                "\(tally[owner.rawValue])/\(total[owner.rawValue])".padding(toLength: 16, withPad: " ", startingAt: 0)
            }
            print("  " + label.padding(toLength: 35, withPad: " ", startingAt: 0) + cells.joined())
        }
        line("executable path (proc_pidpath)", pathOK)
        line("parent pid (proc_pidinfo)", parentOK)
        line("start time (PROC_PIDTBSDINFO)", startOK)
        line("start time (sysctl KERN_PROC_PID)", sysctlStartOK)
        line("working directory (vnode path info)", directoryOK)
        line("audit token (task_name_for_pid)", tokenOK)
        line("signing identity (SecCode, by pid)", signingOK)

        Out.section("Signing identity (SecCodeCopyGuestWithAttributes, SecCodeCopySigningInformation)")
        Out.row("kinds", signerKinds.summary)
        Out.row("dynamic validity (SecCodeCheckValidity)", validity.summary)
        Out.row("failures", signingErrors.summary)
        Out.row("time per process, median", milliseconds(signingTimes.percentile(0.5)))
        Out.row("time per process, 95th percentile", milliseconds(signingTimes.percentile(0.95)))
        Out.row("time for all processes", milliseconds(signingTimes.reduce(0, +)))

        parentChains(entries: entries)
        responsibleProcess(entries: entries, paths: paths)
    }

    // MARK: Parent chain

    private static func parentChains(entries: [pid_t: ProcessEntry]) {
        var directChildOfLaunchd = 0
        var depths: [Double] = []
        for entry in entries.values where entry.owner == .sameUser {
            if entry.parent == 1 { directChildOfLaunchd += 1 }
            var depth = 0
            var current = entry.parent
            while let pid = current, pid > 1, depth < 32 {
                depth += 1
                current = entries[pid]?.parent
            }
            depths.append(Double(depth))
        }
        let own = entries.values.filter { $0.owner == .sameUser }.count
        Out.section("Parent chain, same-user processes")
        Out.row("processes", own)
        Out.row("started directly by launchd (parent pid 1)", "\(directChildOfLaunchd) (\(percent(directChildOfLaunchd, of: own)))")
        Out.row("ancestors before launchd, median", Int(depths.percentile(0.5)))
        Out.row("ancestors before launchd, maximum", Int(depths.max() ?? 0))
    }

    // MARK: Responsible process (undocumented)

    private static func responsibleProcess(entries: [pid_t: ProcessEntry], paths: [pid_t: String]) {
        Out.section("UNDOCUMENTED: responsible process (responsibility_get_pid_responsible_for_pid)")
        guard let responsible else {
            Out.note("symbol not found")
            return
        }
        var answered = Tally<String>()
        var total = Tally<String>()
        var itself = 0
        var other = 0
        var otherIsAncestor = 0
        var otherSameBundle = 0
        var otherOnlyByThisCall = 0
        var launchdChildrenLinked = 0
        var onlyByThisCall = Set<pid_t>()
        for entry in entries.values {
            let owner = entry.owner.rawValue
            total.add(owner)
            let answer = responsible(entry.pid)
            guard answer > 0 else { continue }
            answered.add(owner)
            guard entry.owner == .sameUser else { continue }
            if answer == entry.pid {
                itself += 1
                continue
            }
            other += 1
            if isAncestor(answer, of: entry.pid, entries: entries) {
                otherIsAncestor += 1
            } else if let mine = paths[entry.pid], let theirs = paths[answer],
                      let bundle = outermostBundle(theirs), mine.hasPrefix(bundle + "/") {
                otherSameBundle += 1
            } else {
                otherOnlyByThisCall += 1
                onlyByThisCall.insert(entry.pid)
            }
            if entry.parent == 1 { launchdChildrenLinked += 1 }
        }
        for owner in OwnerClass.allCases where total[owner.rawValue] > 0 {
            Out.row("answered, \(owner.rawValue)", "\(answered[owner.rawValue]) of \(total[owner.rawValue])")
        }
        Out.row("same user: responsible for itself", itself)
        Out.row("same user: another process is responsible", other)
        Out.row("  and that process is an ancestor", "\(otherIsAncestor) (parent chain finds it)")
        Out.row("  not an ancestor, but inside its app bundle", "\(otherSameBundle) (bundle rule finds it)")
        Out.row("  neither", "\(otherOnlyByThisCall) (only this call links them)")
        let systemProvided = onlyByThisCall.filter { pid in
            guard let path = paths[pid] else { return false }
            return path.hasPrefix("/System/") || path.hasPrefix("/usr/")
        }.count
        Out.row("    of those, programs under /System or /usr", systemProvided)
        Out.row("  of all those, started directly by launchd", launchdChildrenLinked)

        // How much of the network activity sits in processes that only this call can tie to an app.
        var scanner = SocketScanner()
        var connected = 0
        var connectedInThose = 0
        var holders = 0
        for result in scanner.scanAll().processes {
            let count = result.sockets.filter { $0.isConnected && !$0.remote.address.isLoopback }.count
            connected += count
            if onlyByThisCall.contains(result.pid), count > 0 {
                connectedInThose += count
                holders += 1
            }
        }
        Out.row("connections to other machines, all readable", connected)
        Out.row("  held by the \"neither\" processes", "\(connectedInThose) in \(holders) processes (\(percent(connectedInThose, of: connected)))")
    }

    private static func isAncestor(_ candidate: pid_t, of pid: pid_t, entries: [pid_t: ProcessEntry]) -> Bool {
        var current = entries[pid]?.parent
        var steps = 0
        while let ancestor = current, ancestor > 0, steps < 32 {
            if ancestor == candidate { return true }
            current = entries[ancestor]?.parent
            steps += 1
        }
        return false
    }

    /// `/Applications/Example.app` for a path anywhere inside that bundle.
    private static func outermostBundle(_ path: String) -> String? {
        guard let range = path.range(of: ".app/") else { return nil }
        return String(path[path.startIndex..<range.lowerBound]) + ".app"
    }

    // MARK: Audit token

    /// The audit token of another process: pid plus the version that tells reused pids apart.
    /// `task_name_for_pid` and `TASK_AUDIT_TOKEN` are in the SDK's Mach headers.
    private static func auditToken(_ pid: pid_t) -> audit_token_t? {
        var name: mach_port_name_t = 0
        guard task_name_for_pid(mach_task_self_, pid, &name) == KERN_SUCCESS else { return nil }
        defer { mach_port_deallocate(mach_task_self_, name) }
        var token = audit_token_t()
        var count = mach_msg_type_number_t(MemoryLayout<audit_token_t>.size / MemoryLayout<natural_t>.size)
        let status = withUnsafeMutablePointer(to: &token) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(name, task_flavor_t(TASK_AUDIT_TOKEN), $0, &count)
            }
        }
        return status == KERN_SUCCESS ? token : nil
    }

    // MARK: Signing identity

    private struct SigningIdentity {
        let kind: String
        let valid: Bool
    }

    private struct SigningError: Error {
        let status: OSStatus
        var name: String {
            switch status {
            case errSecCSUnsigned: return "unsigned"
            case errSecCSNoSuchCode: return "no such code (process gone or not reachable)"
            default: return "OSStatus \(status)"
            }
        }
    }

    private static func signingIdentity(_ pid: pid_t) -> Result<SigningIdentity, SigningError> {
        var code: SecCode?
        let attributes = [kSecGuestAttributePid: pid] as CFDictionary
        var status = SecCodeCopyGuestWithAttributes(nil, attributes, [], &code)
        guard status == errSecSuccess, let code else { return .failure(SigningError(status: status)) }
        var staticCode: SecStaticCode?
        status = SecCodeCopyStaticCode(code, [], &staticCode)
        guard status == errSecSuccess, let staticCode else { return .failure(SigningError(status: status)) }
        var information: CFDictionary?
        status = SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &information)
        guard status == errSecSuccess, let values = information as NSDictionary? else {
            return .failure(SigningError(status: status))
        }
        guard values[kSecCodeInfoIdentifier] is String else {
            return .failure(SigningError(status: errSecCSUnsigned))
        }
        let team = values[kSecCodeInfoTeamIdentifier] as? String
        let flags = (values[kSecCodeInfoFlags] as? NSNumber)?.uint32Value ?? 0
        let platform = (values[kSecCodeInfoPlatformIdentifier] as? NSNumber)?.intValue ?? 0
        let kind: String
        if platform != 0 {
            kind = "part of macOS (platform binary)"
        } else if team != nil {
            kind = "signed with a team identifier"
        } else if flags & SecCodeSignatureFlags.adhoc.rawValue != 0 {
            kind = "ad hoc (no identity)"
        } else {
            kind = "signed, no team identifier"
        }
        let valid = SecCodeCheckValidity(code, [], nil) == errSecSuccess
        return .success(SigningIdentity(kind: kind, valid: valid))
    }
}
