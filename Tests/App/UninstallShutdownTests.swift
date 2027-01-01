// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightExplain
import SightPresentation
import SightUI
import SwiftUI
import Testing

@MainActor
struct UninstallShutdownTests {
    final class Memory: SettingsStorage {
        var calls = 0
        var during: () -> Void = {}

        func setting(forKey _: String) -> SettingValue? {
            .number(7)
        }

        func keep(_: SettingValue?, forKey _: String) {
            calls += 1
            during()
        }
    }

    @Test func `a reentrant close admits no later setting and drains the first one`() {
        let memory = Memory()
        let storage = ClosingSettings(memory)
        #expect(storage.setting(forKey: "one") == .number(7))
        #expect(!storage.canRemove)
        memory.during = {
            storage.close()
            #expect(!storage.canRemove)
        }
        storage.keep(.number(1), forKey: "one")
        memory.during = {}
        #expect(storage.canRemove)
        storage.keep(nil, forKey: "one")
        storage.keep(.number(2), forKey: "late")
        #expect(storage.setting(forKey: "one") == nil)
        #expect(memory.calls == 1)
    }

    @Test func `both endings have a laid out window and working actions before either is shown`() async throws {
        let rig = try RecordingRig()
        let example = UninstallRunTests.Example()
        let parts = try await example.make(rig.make())
        let moved = UninstallNotice(.finished(app: .inTrash, record: .deleted, leftovers: []))
        let stayed = UninstallNotice(.finished(
            app: .couldNotMove, record: .deletedButNotFolder, leftovers: Set(UninstallLeftover.allCases)
        ))
        let display = CGRect(x: 0, y: 0, width: 800, height: 250)
        let measured = parts.visibleFrame
        parts.visibleFrame = { window in
            #expect(measured(window) == (window.screen ?? .main)?.visibleFrame)
            return display
        }
        parts.prepareLastWindow(moved: moved, notMoved: stayed)
        let windows = try #require(parts.windows)
        for (window, notice) in [(windows.moved, moved), (windows.notMoved, stayed)] {
            #expect(!window.isVisible)
            #expect(window.frame.height <= display.height)
            #expect(!window.isRestorable)
            #expect(window.frameAutosaveName.isEmpty)
            #expect(window.title == notice.title)
            let view = try #require(window.contentView)
            #expect(view.frame.width > 0 && view.frame.height > 0)
            let label = try #require(notice.buttons.last?.label)
            typealias Host = NSHostingController<UninstallContentView<UninstallPress>>
            let host = try #require(window.contentViewController as? Host)
            let accessible = NSHostingView(rootView: host.rootView.environment(\.accessibilityEnabled, true))
            accessible.frame = view.bounds
            window.contentView = accessible
            settle(accessible)
            #expect(press(label, in: accessible))
        }
        #expect(example.presses == [.notice(.done), .notice(.quit)])
    }

    private func settle(_ view: NSView) {
        for _ in 0 ..< 3 {
            view.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: .now)
        }
    }

    private func press(_ label: String, in object: AnyObject) -> Bool {
        for item in object.accessibilityChildren?() ?? [] {
            let child = item as AnyObject
            if child.accessibilityLabel?() == label, child.accessibilityPerformPress?() == true {
                return true
            }
            if press(label, in: child) {
                return true
            }
        }
        return false
    }
}
