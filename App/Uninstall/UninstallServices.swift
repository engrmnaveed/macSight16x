// SPDX-License-Identifier: Apache-2.0

import SightPresentation

/// Go through the service even where the switch is off. An item disabled in System Settings is still registered.
struct UninstallLogin: Sendable {
    let service: any LoginItemService

    func turnOff() async -> UninstallLoginItem {
        let wasOn = await service.read().status == .opensAtLogin
        await service.turnOff()
        if await service.read().status == .opensAtLogin {
            return .stillOn
        }
        return wasOn ? .turnedOff : .wasOff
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
