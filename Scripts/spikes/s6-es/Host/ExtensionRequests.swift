// SPDX-License-Identifier: Apache-2.0

import Foundation
import SystemExtensions

/// Receives the system's answers to an activation, deactivation or properties request, and turns each into a fixed
/// event with numbers.
///
/// Requests are made with the main queue, so every answer arrives on the main thread, where the model lives.
final class ExtensionRequests: NSObject, OSSystemExtensionRequestDelegate {
    enum Kind {
        case activation, deactivation, properties
    }

    private let kind: Kind
    private let note: @MainActor @Sendable (HostEventKind, [Int64]) -> Void

    init(kind: Kind, note: @escaping @MainActor @Sendable (HostEventKind, [Int64]) -> Void) {
        self.kind = kind
        self.note = note
    }

    private func record(_ event: HostEventKind, _ numbers: [Int64] = []) {
        let note = note
        MainActor.assumeIsolated {
            note(event, numbers)
        }
    }

    /// A version stamp as its number: the build's UTC date and time, `yyyymmddHHMMSS`, or -1.
    private static func stamp(_ version: String) -> Int64 {
        Int64(version) ?? -1
    }

    func request(
        _: OSSystemExtensionRequest,
        actionForReplacingExtension existing: OSSystemExtensionProperties,
        withExtension replacement: OSSystemExtensionProperties
    ) -> OSSystemExtensionRequest.ReplacementAction {
        record(.activationReplacing, [Self.stamp(existing.bundleVersion), Self.stamp(replacement.bundleVersion)])
        return .replace
    }

    func requestNeedsUserApproval(_: OSSystemExtensionRequest) {
        record(kind == .deactivation ? .deactivationNeedsApproval : .activationNeedsApproval)
    }

    func request(_: OSSystemExtensionRequest, didFinishWithResult result: OSSystemExtensionRequest.Result) {
        switch (kind, result) {
        case (.deactivation, .completed): record(.deactivationCompleted)
        case (.deactivation, _): record(.deactivationCompletesAfterRestart)
        case (_, .completed): record(.activationCompleted)
        case (_, _): record(.activationCompletesAfterRestart)
        }
    }

    func request(_: OSSystemExtensionRequest, didFailWithError error: any Error) {
        let code = ErrorCodes.code(of: error)
        switch kind {
        case .activation: record(.activationFailed, [code])
        case .deactivation: record(.deactivationFailed, [code])
        case .properties: record(.statusFailed, [code])
        }
    }

    /// One event per copy of the client the system knows: enabled, awaiting approval and uninstalling as 0 or 1, and
    /// its version stamp.
    func request(_: OSSystemExtensionRequest, foundProperties properties: [OSSystemExtensionProperties]) {
        for found in properties {
            record(.statusFound, [
                found.isEnabled ? 1 : 0, found.isAwaitingUserApproval ? 1 : 0, found.isUninstalling ? 1 : 0,
                Self.stamp(found.bundleVersion),
            ])
        }
    }
}
