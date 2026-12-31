// SPDX-License-Identifier: Apache-2.0

/// What macOS says of Sight among the login items.
public enum LoginItemStatus: Sendable, Hashable, CaseIterable {
    /// Sight opens at login.
    case opensAtLogin
    /// Sight is not among the login items, or macOS knows of no such item.
    case off
    /// Sight is among them, and off until the person turns it on in System Settings.
    case offInSystemSettings
    /// macOS gave a status this version of Sight does not know. The Settings switch still shows off.
    case unknown
}

/// One look at the login item: what macOS says, and whether Sight runs from a place that lasts.
public struct LoginItemReading: Sendable, Hashable {
    /// What macOS says.
    public let status: LoginItemStatus

    /// Whether Sight runs from a place that will be there at the next login. A disk image is not one, and nor is a
    /// place that macOS runs a downloaded app from for a while.
    public let isInPlaceThatLasts: Bool

    /// Makes a reading.
    public init(status: LoginItemStatus, isInPlaceThatLasts: Bool) {
        self.status = status
        self.isInPlaceThatLasts = isInPlaceThatLasts
    }
}

/// The one way to macOS's login items (docs/engineering/views.md §17.2).
///
/// The app has the only one that reaches macOS, in one file. Tests and previews play it, and demo mode is given none,
/// so neither can add or remove a login item. Neither change says whether it worked: whoever asked for one reads again
/// and believes that, since macOS reports an item that is already as asked for as an error too.
public protocol LoginItemService: Sendable {
    /// What macOS says now.
    func read() async -> LoginItemReading

    /// Asks macOS to open Sight at login, from the next login on.
    func turnOn() async

    /// Asks macOS to stop opening Sight at login. The running app goes on.
    func turnOff() async

    /// Opens System Settings at the login items.
    @MainActor func openSystemSettings()
}
