// SPDX-License-Identifier: Apache-2.0

import Foundation
import ServiceManagement
import SightCore
import SightPresentation

/// Sight among macOS's login items: the one file that reaches them, and the only one that imports `ServiceManagement`
/// (docs/engineering/views.md §17.2; `Scripts/check-imports.swift` holds it).
///
/// Only `LoginItemModel` calls it, and it asks for a change only when the person uses the switch. Neither call throws
/// on: the model reads again and believes what macOS says then, since macOS calls an item that is already as asked for
/// an error too. The error goes to the log.
struct LoginItem: LoginItemService {
    @concurrent
    func read() async -> LoginItemReading {
        LoginItemReading(status: Self.status(SMAppService.mainApp.status), isInPlaceThatLasts: AppPlace.lasts)
    }

    @concurrent
    func turnOn() async {
        do {
            try SMAppService.mainApp.register()
        } catch {
            let (kind, code) = Self.reason(error)
            SightLog(.app).error(
                "macOS did not add the login item: \(kind, privacy: .public) \(code, privacy: .public)"
            )
        }
    }

    @concurrent
    func turnOff() async {
        do {
            try await SMAppService.mainApp.unregister()
        } catch {
            let (kind, code) = Self.reason(error)
            SightLog(.app).error(
                "macOS did not take the login item away: \(kind, privacy: .public) \(code, privacy: .public)"
            )
        }
    }

    @MainActor
    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    /// What macOS's word means for the row. An app that macOS has never heard of is not found, and is as off as one
    /// that was taken off the list.
    private static func status(_ status: SMAppService.Status) -> LoginItemStatus {
        switch status {
        case .enabled: .opensAtLogin
        case .requiresApproval: .offInSystemSettings
        case .notRegistered, .notFound: .off
        @unknown default: .unknown
        }
    }

    /// What the log says of an error: whose number it is, in one of our own words, and the number. A number alone
    /// means a different thing in each domain, and a domain's own text is never public in the log.
    private static func reason(_ error: any Error) -> (kind: StaticString, code: Int) {
        let error = error as NSError
        let kind: StaticString = switch error.domain {
        case SMAppServiceErrorDomain: "service error"
        case NSOSStatusErrorDomain: "system status"
        case NSPOSIXErrorDomain: "POSIX error"
        case NSCocoaErrorDomain: "Cocoa error"
        default: "another error"
        }
        return (kind, error.code)
    }
}
