// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import S1Shared

/// `xpc-probe --app <path>` (question 20, ruling L-2): asks the installed filter for a snapshot from a client that is
/// not signed with the team, which its listener must refuse. The lab sets no code-signing requirement of its own and
/// is signed by no team. It reads the Mach service's name from the extension's Info.plist inside the app given, uses
/// it only to connect, and never prints, logs or reports it: the report says only refused, accepted or no answer.
enum XPCProbe {
    static let timeoutNs: UInt64 = 10 * Nanoseconds.second
    /// The largest Info.plist read, and the longest name accepted.
    static let plistLimit = 262_144
    static let nameLimit = 128

    /// The lab gives the filter `timeoutNs` to answer; a test that asks what the answer is, and not how soon it comes,
    /// gives a slow machine longer.
    static func run(app: URL, answerWithinNs: UInt64 = timeoutNs) async -> XPCProbeRecord {
        let began = uptimeNanoseconds()
        guard let extensionURL = onlyExtension(in: app) else {
            return XPCProbeRecord(outcome: .extensionNotFound)
        }
        guard let service = serviceName(inExtension: extensionURL) else {
            return XPCProbeRecord(outcome: .serviceNameNotFound)
        }
        let outcome = await probe(service: service, answerWithinNs: answerWithinNs)
        return XPCProbeRecord(outcome: outcome, elapsedNs: uptimeNanoseconds() - began)
    }

    /// The one system extension in the app's `Contents/Library/SystemExtensions`, as the file system lists it; nil when
    /// there is none or more than one.
    static func onlyExtension(in app: URL) -> URL? {
        let folder = app.appending(components: "Contents", "Library", "SystemExtensions", directoryHint: .isDirectory)
        let entries = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let extensions = entries.filter { $0.pathExtension == "systemextension" }
        return extensions.count == 1 ? extensions.first : nil
    }

    /// `NetworkExtension.NEMachServiceName` from the extension's Info.plist, read up to a limit, when it has the shape
    /// of a service name (letters, digits, dots, dashes and underscores, at most `nameLimit` bytes); nil otherwise.
    static func serviceName(inExtension extensionURL: URL) -> String? {
        let plist = extensionURL.appending(components: "Contents", "Info.plist", directoryHint: .notDirectory)
        guard let handle = try? FileHandle(forReadingFrom: plist) else {
            return nil
        }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: plistLimit + 1), data.count <= plistLimit,
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let network = info["NetworkExtension"] as? [String: Any],
              let name = network["NEMachServiceName"] as? String
        else {
            return nil
        }
        return isServiceName(name) ? name : nil
    }

    static func isServiceName(_ name: String) -> Bool {
        let bytes = Array(name.utf8)
        return !bytes.isEmpty && bytes.count <= nameLimit && bytes.allSatisfy { byte in
            (byte >= UInt8(ascii: "a") && byte <= UInt8(ascii: "z")) ||
                (byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "Z"))
                || (byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9"))
                || byte == UInt8(ascii: ".") || byte == UInt8(ascii: "-") || byte == UInt8(ascii: "_")
        }
    }

    /// Connects to `service` with no requirement of its own, asks for a snapshot, and gives what happened first: an
    /// error or an ending (refused), a reply of any kind (accepted), or nothing within `answerWithinNs`. Every handler
    /// is `@Sendable`, since XPC calls them on its own queue.
    static func probe(service: String, answerWithinNs: UInt64 = timeoutNs) async -> XPCProbeOutcome {
        let connection = NSXPCConnection(machServiceName: service, options: [])
        connection.remoteObjectInterface = NSXPCInterface(with: S1FilterControl.self)
        let outcome = await withCheckedContinuation { (continuation: CheckedContinuation<XPCProbeOutcome, Never>) in
            let once = Once()
            let finish: @Sendable (XPCProbeOutcome) -> Void = { outcome in
                if once.claim() {
                    continuation.resume(returning: outcome)
                }
            }
            connection.interruptionHandler = { @Sendable in finish(.refused) }
            connection.invalidationHandler = { @Sendable in finish(.refused) }
            connection.resume()
            let proxy = connection.remoteObjectProxyWithErrorHandler { @Sendable _ in finish(.refused) }
            DispatchQueue.global().asyncAfter(deadline: .now() + .nanoseconds(Int(clamping: answerWithinNs))) {
                finish(.noAnswer)
            }
            guard let control = proxy as? S1FilterControl else {
                finish(.refused)
                return
            }
            // What a reply holds is not looked at: that one came is the answer.
            control.snapshot(version: ControlProtocol.version) { @Sendable _ in finish(.accepted) }
        }
        connection.invalidate()
        return outcome
    }
}
