// SPDX-License-Identifier: Apache-2.0

import Observation
import SightUI

/// The row "Open 16x Sight at login" (E1; docs/engineering/views.md §17.2).
///
/// It keeps nothing: the switch stands where macOS says it stands, read when the window opens, when Sight becomes
/// active again and after each change, and never on a timer. So a choice made in System Settings is shown and never
/// overruled. A change that did not take puts the switch back and says so.
///
/// One change at a time: while macOS works on one, the switch stands where it was put and a press does nothing, and a
/// look is left out, since the change ends with one. The switch stays usable meanwhile, since AppKit takes the
/// keyboard's focus from a control that is disabled and does not give it back. An answer to a look counts only if
/// nothing began after it.
@MainActor
@Observable
public final class LoginItemModel {
    /// What the row shows.
    public private(set) var row: LoginItemRow

    /// Told what VoiceOver is to say: the row's line, when macOS did not follow the switch and it goes back by itself.
    @ObservationIgnored public var onAnnounce: ((String) -> Void)?

    @ObservationIgnored private let service: (any LoginItemService)?

    /// What the last change asked for, while macOS says otherwise.
    @ObservationIgnored private var asked: Bool?

    /// Whether macOS works on a change.
    @ObservationIgnored private var isChanging = false

    /// Counts the looks and the changes, so an answer that comes late is known.
    @ObservationIgnored private var turn = 0

    /// Makes the row, or one that cannot be used when there is no service, as in demo mode. Nothing is asked of macOS
    /// before the window opens, and until it has answered the switch cannot be used.
    public init(service: (any LoginItemService)?) {
        self.service = service
        row = LoginItemRow(isOn: false, canChange: false, line: service == nil ? .demoMode : .caption)
    }

    /// The window opened: reads anew, and forgets what went wrong the last time.
    public func windowOpened() async {
        guard !isChanging else { return }
        asked = nil
        await refresh()
    }

    /// Reads what macOS says now.
    public func refresh() async {
        guard let service, !isChanging else { return }
        turn += 1
        let current = turn
        let reading = await service.read()
        guard current == turn else { return }
        show(reading)
    }

    /// Takes the switch: asks macOS for it, then shows what macOS says.
    public func set(_ isOn: Bool) async {
        guard let service, !isChanging, row.canChange, row.isOn != isOn else { return }
        isChanging = true
        turn += 1
        row = LoginItemRow(isOn: isOn, canChange: true, line: .caption)
        if isOn {
            await service.turnOn()
        } else {
            await service.turnOff()
        }
        let reading = await service.read()
        asked = isOn
        isChanging = false
        show(reading)
        if row.isOn != isOn {
            onAnnounce?(row.words)
        }
    }

    /// Opens System Settings at the login items.
    public func openSystemSettings() {
        service?.openSystemSettings()
    }

    private func show(_ reading: LoginItemReading) {
        row = Self.row(for: reading, asked: asked)
        // Once macOS says what was asked for, or that the person chose otherwise in System Settings, the change is
        // over: what it says later is no failure of the switch.
        if row.line != .notAdded, row.line != .notRemoved {
            asked = nil
        }
    }

    /// The row for what macOS says, given what a change asked for, if one did and macOS did not follow it before.
    static func row(for reading: LoginItemReading, asked: Bool?) -> LoginItemRow {
        if reading.status == .opensAtLogin {
            return LoginItemRow(isOn: true, canChange: true, line: asked == false ? .notRemoved : .caption)
        }
        guard reading.isInPlaceThatLasts else {
            return LoginItemRow(isOn: false, canChange: false, line: .moveToApplications)
        }
        if reading.status == .offInSystemSettings {
            return LoginItemRow(isOn: false, canChange: true, line: .offInSystemSettings)
        }
        return LoginItemRow(isOn: false, canChange: true, line: asked == true ? .notAdded : .caption)
    }
}
