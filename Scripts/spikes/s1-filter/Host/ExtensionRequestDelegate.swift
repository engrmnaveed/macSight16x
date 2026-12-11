// SPDX-License-Identifier: Apache-2.0

import Foundation
import NetworkExtension
import SystemExtensions

/// Receives the system's answers to an activation or deactivation request, and turns each into a fixed event.
///
/// Requests are made with the main queue, so every answer arrives on the main thread, where the model lives.
final class ExtensionRequestDelegate: NSObject, OSSystemExtensionRequestDelegate {
    enum Kind {
        case activation, deactivation
    }

    private let kind: Kind
    private let record: @MainActor @Sendable (HostEventKind, ErrorDomainKind, Int64, Int64) -> Void

    init(kind: Kind, record: @escaping @MainActor @Sendable (HostEventKind, ErrorDomainKind, Int64, Int64) -> Void) {
        self.kind = kind
        self.record = record
    }

    private func note(
        _ event: HostEventKind,
        _ domain: ErrorDomainKind = .none,
        _ code: Int64 = 0,
        _ detail: Int64 = 0
    ) {
        let record = record
        MainActor.assumeIsolated {
            record(event, domain, code, detail)
        }
    }

    func request(
        _: OSSystemExtensionRequest,
        actionForReplacingExtension existing: OSSystemExtensionProperties,
        withExtension replacement: OSSystemExtensionProperties
    ) -> OSSystemExtensionRequest.ReplacementAction {
        let old = BuildStamp.parse(existing.bundleVersion)?.number ?? -1
        let new = BuildStamp.parse(replacement.bundleVersion)?.number ?? -1
        note(.activationReplacing, .none, old, new)
        return .replace
    }

    func requestNeedsUserApproval(_: OSSystemExtensionRequest) {
        note(kind == .activation ? .activationNeedsApproval : .deactivationNeedsApproval)
    }

    func request(_: OSSystemExtensionRequest, didFinishWithResult result: OSSystemExtensionRequest.Result) {
        switch (kind, result) {
        case (.activation, .completed): note(.activationCompleted)
        case (.activation, _): note(.activationCompletesAfterRestart, .none, Int64(result.rawValue))
        case (.deactivation, .completed): note(.deactivationCompleted)
        case (.deactivation, _): note(.deactivationCompletesAfterRestart, .none, Int64(result.rawValue))
        }
    }

    func request(_: OSSystemExtensionRequest, didFailWithError error: Error) {
        let (domain, code) = ErrorCodes.of(error)
        note(kind == .activation ? .activationFailed : .deactivationFailed, domain, code)
    }
}

/// An error as a domain and a number, never its message.
enum ErrorCodes {
    static func of(_ error: Error?) -> (ErrorDomainKind, Int64) {
        guard let error else {
            return (.none, 0)
        }
        let nsError = error as NSError
        let domain: ErrorDomainKind = switch nsError.domain {
        case OSSystemExtensionErrorDomain: .systemExtension
        case NEFilterErrorDomain: .networkExtensionFilter
        case NSCocoaErrorDomain: .cocoa
        case NSPOSIXErrorDomain: .posix
        case NSMachErrorDomain: .mach
        default: .other
        }
        return (domain, Int64(nsError.code))
    }
}
