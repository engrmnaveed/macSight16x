// SPDX-License-Identifier: Apache-2.0

import SightPresentation

/// Go through the service even where the switch is off. An item disabled in System Settings is still registered.
struct UninstallLogin: Sendable {
    let service: any LoginItemService

    func turnOff() async -> UninstallLoginItem {
        let before = await service.read().status
        await service.turnOff()
        switch await service.read().status {
        case .opensAtLogin, .unknown: return .stillOn
        case .off, .offInSystemSettings: break
        }
        return switch before {
        case .opensAtLogin: .turnedOff
        case .off, .offInSystemSettings: .wasOff
        case .unknown: .wasUnknown
        }
    }

    func turnOn() async -> Bool {
        await service.turnOn()
        return await service.read().status == .opensAtLogin
    }
}

/// The same updater that owns the running check, if this copy has one.
@MainActor
struct UninstallUpdates {
    let updates: AppUpdates?

    func updateStage() -> UninstallUpdateStage {
        updates?.uninstallStage ?? .nothing
    }

    func stopUpdates(within limit: Duration) async -> Bool {
        await updates?.stopUpdates(within: limit) ?? true
    }

    func resumeUpdates() {
        updates?.resumeUpdates()
    }
}
