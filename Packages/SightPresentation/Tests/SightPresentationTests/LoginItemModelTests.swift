// SPDX-License-Identifier: Apache-2.0

@testable import SightPresentation
import SightUI
import Testing

/// The row "Open 16x Sight at login" (E1): it says what macOS says, never what was only asked for
/// (docs/engineering/views.md §17.2).
@Suite(.hangCeiling)
@MainActor
struct LoginItemModelTests {
    typealias Row = LoginItemRow

    /// A model whose window has opened: the state is read once.
    static func opened(_ service: ScriptedLoginItem) async -> LoginItemModel {
        let model = LoginItemModel(service: service)
        await model.windowOpened()
        return model
    }

    // MARK: What macOS says

    /// The rows for one answer of macOS: when nothing was asked for, when on was, and when off was.
    struct Rows {
        let status: LoginItemStatus
        let isInPlaceThatLasts: Bool
        let askedNothing: Row
        let askedOn: Row
        let askedOff: Row
    }

    @Test func `the row for every answer of macOS, asked for nothing, on or off`() {
        let onRow = Row(isOn: true, canChange: true, line: .caption)
        let offRow = Row(isOn: false, canChange: true, line: .caption)
        let notAdded = Row(isOn: false, canChange: true, line: .notAdded)
        let notRemoved = Row(isOn: true, canChange: true, line: .notRemoved)
        let offThere = Row(isOn: false, canChange: true, line: .offInSystemSettings)
        let moveFirst = Row(isOn: false, canChange: false, line: .moveToApplications)
        let table = [
            Rows(
                status: .opensAtLogin, isInPlaceThatLasts: true,
                askedNothing: onRow, askedOn: onRow, askedOff: notRemoved
            ),
            Rows(status: .off, isInPlaceThatLasts: true, askedNothing: offRow, askedOn: notAdded, askedOff: offRow),
            Rows(status: .unknown, isInPlaceThatLasts: true, askedNothing: offRow, askedOn: notAdded, askedOff: offRow),
            Rows(
                status: .offInSystemSettings, isInPlaceThatLasts: true,
                askedNothing: offThere, askedOn: offThere, askedOff: offThere
            ),
            // From a disk image the item cannot be turned on. One that is on, from a copy elsewhere, can be turned off.
            Rows(
                status: .opensAtLogin, isInPlaceThatLasts: false,
                askedNothing: onRow, askedOn: onRow, askedOff: notRemoved
            ),
            Rows(
                status: .off, isInPlaceThatLasts: false,
                askedNothing: moveFirst, askedOn: moveFirst, askedOff: moveFirst
            ),
            Rows(
                status: .unknown, isInPlaceThatLasts: false,
                askedNothing: moveFirst, askedOn: moveFirst, askedOff: moveFirst
            ),
            Rows(
                status: .offInSystemSettings, isInPlaceThatLasts: false,
                askedNothing: moveFirst, askedOn: moveFirst, askedOff: moveFirst
            ),
        ]
        #expect(table.count == LoginItemStatus.allCases.count * 2)
        for rows in table {
            let reading = LoginItemReading(status: rows.status, isInPlaceThatLasts: rows.isInPlaceThatLasts)
            #expect(LoginItemModel.row(for: reading, asked: nil) == rows.askedNothing, "\(reading)")
            #expect(LoginItemModel.row(for: reading, asked: true) == rows.askedOn, "\(reading)")
            #expect(LoginItemModel.row(for: reading, asked: false) == rows.askedOff, "\(reading)")
        }
    }

    @Test func `before the first answer the switch cannot be used, and nothing was asked`() async {
        let service = ScriptedLoginItem(.opensAtLogin)
        let model = LoginItemModel(service: service)
        #expect(model.row == Row(isOn: false, canChange: false, line: .caption))
        #expect(service.calls.isEmpty)
        await model.set(true)
        #expect(service.calls.isEmpty)
    }

    /// Sight never adds itself: opening the window and looking again only read.
    @Test func `opening the window and looking again only read`() async {
        for status in LoginItemStatus.allCases {
            let service = ScriptedLoginItem(status)
            let model = await Self.opened(service)
            await model.refresh()
            #expect(service.calls == [.read, .read])
        }
    }

    /// The person can change it in System Settings while the window is open.
    @Test func `a change made in System Settings shows at the next look`() async {
        let service = ScriptedLoginItem(.opensAtLogin)
        let model = await Self.opened(service)
        #expect(model.row.isOn)
        service.reading = LoginItemReading(status: .offInSystemSettings, isInPlaceThatLasts: true)
        await model.refresh()
        #expect(model.row == Row(isOn: false, canChange: true, line: .offInSystemSettings))
    }

    // MARK: Turning it on and off

    @Test func `the switch turned on, then off`() async {
        let service = ScriptedLoginItem(.off)
        let model = await Self.opened(service)
        await model.set(true)
        #expect(model.row == Row(isOn: true, canChange: true, line: .caption))
        await model.set(false)
        #expect(model.row == Row(isOn: false, canChange: true, line: .caption))
        #expect(service.calls == [.read, .turnOn, .read, .turnOff, .read])
    }

    @Test func `the switch pressed where it already is asks for nothing`() async {
        let service = ScriptedLoginItem(.opensAtLogin)
        let model = await Self.opened(service)
        await model.set(true)
        #expect(service.calls == [.read])
    }

    @Test func `turning it on that does nothing puts the switch back and says so`() async {
        let service = ScriptedLoginItem(.off)
        service.afterTurningOn = nil
        let model = await Self.opened(service)
        await model.set(true)
        #expect(model.row == Row(isOn: false, canChange: true, line: .notAdded))
    }

    @Test func `turning it off that does nothing leaves the switch on and says so`() async {
        let service = ScriptedLoginItem(.opensAtLogin)
        service.afterTurningOff = nil
        let model = await Self.opened(service)
        await model.set(false)
        #expect(model.row == Row(isOn: true, canChange: true, line: .notRemoved))
    }

    /// macOS keeps the person's own choice in System Settings above what an app asks for.
    @Test func `turned on while it is off in System Settings, the row says where it is off`() async {
        let service = ScriptedLoginItem(.offInSystemSettings)
        service.afterTurningOn = nil
        let model = await Self.opened(service)
        await model.set(true)
        #expect(model.row == Row(isOn: false, canChange: true, line: .offInSystemSettings))
        #expect(service.calls == [.read, .turnOn, .read])
    }

    @Test func `what went wrong stands while it is still so, and goes once it is not`() async {
        let service = ScriptedLoginItem(.off)
        service.afterTurningOn = nil
        let model = await Self.opened(service)
        await model.set(true)
        await model.refresh()
        #expect(model.row.line == .notAdded)
        // The person added it in System Settings, and took it off again: that is no failure of the switch.
        service.reading = LoginItemReading(status: .opensAtLogin, isInPlaceThatLasts: true)
        await model.refresh()
        #expect(model.row == Row(isOn: true, canChange: true, line: .caption))
        service.reading = LoginItemReading(status: .off, isInPlaceThatLasts: true)
        await model.refresh()
        #expect(model.row == Row(isOn: false, canChange: true, line: .caption))
    }

    /// The same after a choice in System Settings ended what was asked for.
    @Test func `off in System Settings, then taken off the list, is no failure of the switch`() async {
        let service = ScriptedLoginItem(.off)
        service.afterTurningOn = .offInSystemSettings
        let model = await Self.opened(service)
        await model.set(true)
        #expect(model.row.line == .offInSystemSettings)
        service.reading = LoginItemReading(status: .off, isInPlaceThatLasts: true)
        await model.refresh()
        #expect(model.row.line == .caption)
    }

    @Test func `the window opened again has forgotten what went wrong`() async {
        let service = ScriptedLoginItem(.off)
        service.afterTurningOn = nil
        let model = await Self.opened(service)
        await model.set(true)
        #expect(model.row.line == .notAdded)
        await model.windowOpened()
        #expect(model.row.line == .caption)
    }

    // MARK: What VoiceOver says by itself

    /// The switch goes back by itself, with no press of the person's on it, so the row's line is said. A change that
    /// took is heard from the switch, and a look says nothing, whatever it finds.
    @Test func `a change that did not take is said, once, in the row's words`() async {
        var said: [String] = []
        let service = ScriptedLoginItem(.off)
        let model = await Self.opened(service)
        model.onAnnounce = { said.append($0) }
        await model.set(true)
        await model.set(false)
        #expect(said.isEmpty)

        service.afterTurningOn = nil
        await model.set(true)
        #expect(said == ["macOS didn't add Sight to the login items."])
        await model.refresh()
        await model.windowOpened()
        #expect(said.count == 1)
        await model.set(true)
        #expect(said.count == 2)
    }

    @Test(arguments: [
        (LoginItemStatus.opensAtLogin, "macOS didn't take Sight off the login items. Turn it off in System Settings."),
        (.offInSystemSettings, "Off in System Settings, so Sight doesn't open at login."),
    ])
    func `it says how it stands with macOS`(status: LoginItemStatus, words: String) async {
        var said: [String] = []
        let service = ScriptedLoginItem(status)
        service.afterTurningOn = nil
        service.afterTurningOff = nil
        let model = await Self.opened(service)
        model.onAnnounce = { said.append($0) }
        await model.set(!model.row.isOn)
        #expect(said == [words])
    }

    // MARK: Answers that come late

    /// The switch is not disabled meanwhile: it would lose the keyboard's focus for good.
    @Test func `while macOS works the switch stands where it was put, and a press does nothing`() async {
        let service = ScriptedLoginItem(.off)
        let model = await Self.opened(service)
        service.hold(.turnOn)
        let change = Task { await model.set(true) }
        await service.began(.turnOn)
        #expect(model.row == Row(isOn: true, canChange: true, line: .caption))
        // Neither a second press nor a look does anything meanwhile.
        await model.set(false)
        await model.refresh()
        await model.windowOpened()
        #expect(service.calls == [.read, .turnOn])
        #expect(model.row == Row(isOn: true, canChange: true, line: .caption))
        service.letGo(.turnOn)
        await change.value
        #expect(model.row == Row(isOn: true, canChange: true, line: .caption))
        #expect(service.calls == [.read, .turnOn, .read])
    }

    @Test func `a look that began before the switch was pressed says nothing after it`() async {
        let service = ScriptedLoginItem(.off)
        let model = await Self.opened(service)
        service.hold(.read)
        let look = Task { await model.refresh() }
        await service.began(.read)
        await model.set(true)
        #expect(model.row == Row(isOn: true, canChange: true, line: .caption))
        service.letGo(.read)
        await look.value
        #expect(model.row == Row(isOn: true, canChange: true, line: .caption))
    }

    @Test func `of two looks the later one counts, whichever answers first`() async {
        let service = ScriptedLoginItem(.off)
        let model = await Self.opened(service)
        service.hold(.read)
        let look = Task { await model.refresh() }
        await service.began(.read)
        service.reading = LoginItemReading(status: .opensAtLogin, isInPlaceThatLasts: true)
        await model.refresh()
        #expect(model.row.isOn)
        service.letGo(.read)
        await look.value
        #expect(model.row.isOn)
    }

    // MARK: System Settings, and demo mode

    @Test func `the button opens System Settings`() async {
        let service = ScriptedLoginItem(.offInSystemSettings)
        let model = await Self.opened(service)
        model.openSystemSettings()
        #expect(service.calls == [.read, .openSystemSettings])
    }

    /// Demo mode has no service at all, so there is nothing that could reach macOS.
    @Test func `in demo mode the row shows, cannot be used and says why`() async {
        let model = LoginItemModel(service: nil)
        let row = Row(isOn: false, canChange: false, line: .demoMode)
        #expect(model.row == row)
        await model.windowOpened()
        await model.refresh()
        await model.set(true)
        model.openSystemSettings()
        #expect(model.row == row)
    }
}
