// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// What the hold prompt's window is and must never do, and how it is joined to its feed, read from the app's sources of
/// it (views.md §12.14). No package has the app's windows, and a test puts none on a screen. So these tests hold the
/// lines that make the window one that takes no keyboard, and those that tell the feed what the person's second is
/// counted by. They do not show that macOS does as it is told: a person does (views.md §12.14, "What no test holds").
@Suite(.hangCeiling)
struct HoldWindowSourceTests {
    private static let window = "HoldPromptWindow.swift"
    private static let controller = "HoldPromptController.swift"
    private static let turns = "HoldPromptTurns.swift"

    /// Lines of code without their indentation, comments and empty lines left out.
    private static func lines(_ text: String) -> [String] {
        text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("//") }
    }

    /// The lines of code of a source of the app's.
    static func code(_ file: String) throws -> [String] {
        try lines(String(contentsOf: ActivityDemoTests.root.appending(path: "App/\(file)"), encoding: .utf8))
    }

    /// What would take the keyboard or the front from the app the person works in, read a key, draw like the system,
    /// look at other apps' windows, or write a hold's words somewhere.
    private static let refused = [
        "makeKey", "makeMain", "becomeKey", "becomeMain", "activate(", "makeFirstResponder", "becomesKeyOnlyIfNeeded",
        "keyDown", "performKeyEquivalent", "cancelOperation", "MonitorForEvents", "NSAlert", "runModal", "CGWindowList",
        "CGEvent", ".titled", ".closable", "SightLog", "print(", "debugPrint(", "NSLog", "UserDefaults", "Pasteboard",
    ]

    @Test(arguments: [window, controller, turns])
    func `no source takes the keyboard, the front or a key, nor writes a word down`(_ file: String) throws {
        for line in try Self.code(file) {
            for spelling in Self.refused {
                #expect(!line.contains(spelling), "\(file): \(line)")
            }
        }
    }

    @Test func `the window can be neither the key nor the main one`() throws {
        let code = try Self.code(Self.window).joined(separator: "\n")
        for name in ["canBecomeKey", "canBecomeMain"] {
            #expect(code.contains("override var \(name): Bool {\nfalse\n}"), "\(name)")
        }
        #expect(code.contains("styleMask: [.borderless, .nonactivatingPanel],"))
    }

    /// Each set once, to this, in the window's own source: over a full-screen app and on every Space, taking clicks
    /// where it is clear, staying when the app is hidden, and telling VoiceOver what it is and nothing of the hold.
    @Test(arguments: [
        ("static let promptLevel", "NSWindow.Level.statusBar"),
        ("level", "Self.promptLevel"),
        ("collectionBehavior", "[.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]"),
        ("ignoresMouseEvents", "false"),
        ("hidesOnDeactivate", "false"),
        ("canHide", "false"),
        ("worksWhenModal", "true"),
        ("isMovable", "false"),
        ("animationBehavior", ".none"),
        ("isOpaque", "false"),
        ("backgroundColor", ".clear"),
        ("hasShadow", "true"),
        ("title", "HoldWindow.accessibilityLabel"),
    ])
    func `the window's properties are as decided`(property: String, value: String) throws {
        let all = try Self.code(Self.window) + Self.code(Self.controller)
        #expect(all.filter { $0.hasPrefix("\(property) = ") || $0.contains(".\(property) = ") }
            == ["\(property) = \(value)"])
    }

    /// Left to itself AppKit gives a borderless, non-activating panel the subrole of a system dialog.
    @Test func `nobody is told that it is a dialog of the system's`() throws {
        #expect(try Self.code(Self.window).filter { $0.contains("setAccessibility") } == [
            "setAccessibilityLabel(HoldWindow.accessibilityLabel)", "setAccessibilitySubrole(.floatingWindow)",
        ])
    }

    /// The one way it comes, which makes no window the key one.
    @Test func `it comes to the front without the keyboard`() throws {
        #expect(try Self.code(Self.controller).filter { $0.contains("order") && $0.contains("(") } == [
            "window.orderFrontRegardless()", "made?.window.orderOut(nil)",
        ])
    }

    /// A line taken out, emptied, changed, added between them or moved to another function fails here, and code that is
    /// rewritten is changed here too, knowingly.
    @Test(arguments: wirings)
    func `the window is joined to its feed`(wiring: Wiring) throws {
        let code = try Self.code(wiring.file)
        for block in wiring.code.components(separatedBy: "\n\n") {
            let block = Self.lines(block)
            let count = code.indices.count { code[$0...].starts(with: block) }
            #expect(count == 1, "App/\(wiring.file) no longer has, once and whole:\n\(block.joined(separator: "\n"))")
        }
    }

    /// Each is listened to in one place, which is held above.
    @Test func `each of macOS's reports is asked for once`() throws {
        #expect(try Self.code(Self.controller).count { $0.contains("Notification, of: ") } == 3)
    }
}

// MARK: - The app's wiring

extension HoldWindowSourceTests {
    /// The code that joins one thing, in one source: blocks of lines, an empty one between two, each whole and in its
    /// order.
    struct Wiring: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let file: String
        let code: String

        init(_ what: String, _ file: String, _ code: String) {
            testDescription = what
            self.file = file
            self.code = code
        }
    }

    static let wirings = [
        begins, demo, content, voice, reports, coming, visibility, delegate, second, drawing, events, clicks, turnEnds,
        stops, level, place, changes, activation, glance, under,
    ]

    // MARK: What it shows and says

    private static let begins = Wiring("the app makes it in demo mode alone, and starts it", "AppDelegate.swift", """
        let holdPrompt = DemoMode.showsHold(in: arguments) ? Self.holdPrompt(day, under: controller) : nil

    private static func holdPrompt(_ day: DemoDay?, under item: StatusItemController) -> HoldPromptController? {
        guard let feed = day.flatMap(DemoHoldFeed.make) else { return nil }
        let prompt = HoldPromptController(feed: feed, statusItem: item)
        Task { [weak prompt] in
            try? await Task.sleep(for: .seconds(1))
            prompt?.start()
        }
        return prompt
    }
    """)

    private static let content = Wiring("it draws what the feed shows, and its controls call the feed", controller, """
    func start() {
        feed.start()
    }

        let hosting = NSHostingController(rootView: HoldPromptRootView(
            feed: feed,
            onHeightChange: { [weak self] in Task { self?.fit() } }
        ))
        hosting.sizingOptions = []
        let window = HoldPromptWindow(content: hosting.view)

    var body: some View {
        GlanceHanger(onHeightChange: { _ in onHeightChange() }, content: {
            switch feed.shown {
            case let .hold(prompt, state): HoldPromptView(prompt, state: state, actions: feed.actions)
            case let .notice(words): HoldNoticeView(words)
            case nil: EmptyView()
            }
        })
    """)

    /// How an announcement is made is held by `SettingsWindowSourceTests`, whose window makes them too.
    private static let voice = Wiring("what the feed gives VoiceOver to say is announced", controller, """
        feed.onAnnounce = { Announcement.post($0) }
    """)

    // MARK: What macOS says of the window

    private static let reports = Wiring("each of macOS's reports goes to the function that is for it", controller, """
        observe(NSApplication.didChangeScreenParametersNotification, of: nil) { $0.displaysChanged() }

        observe(NSWindow.didMoveNotification, of: window) { $0.reportPlace() }
        observe(NSWindow.didChangeOcclusionStateNotification, of: window) { $0.reportSight() }

        observers.append(center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self.map(report)
            }
        })

    private func displaysChanged() {
        guard let window = made?.window, window.isVisible else { return }
        window.setFrame(place(window.frame.size), display: true)
        onStanding?(window.frame)
        feed.displaysChanged(windowAt: window.frame)
    }

    private func reportPlace() {
        guard let window = made?.window, window.isVisible else { return }
        feed.windowStands(at: window.frame)
        onStanding?(window.frame)
    }

    private func reportSight() {
        guard let window = made?.window, window.isVisible else { return }
        feed.windowIsSeen(window.occlusionState.contains(.visible))
    }
    """)

    private static let coming = Wiring("it says where it came, and asks once whether it can be seen", controller, """
    private static let firstLook: Duration = .milliseconds(250)

    private func show() {
        turns.start()
        let (window, hosting) = made ?? make()
        made = (window, hosting)
        window.setFrame(place(CGSize(width: HoldWindow.width, height: Self.contentHeight(in: hosting))), display: true)
        window.orderFrontRegardless()
        window.invalidateShadow()
        onStanding?(window.frame)
        feed.windowCame(at: window.frame)
        Task { [weak self] in
            try? await Task.sleep(for: Self.firstLook)
            self?.reportSight()
        }
    }
    """)

    private static let visibility = Wiring("the displays' sleep and another session reach the feed", controller, """
    func visibilityChanged(_ visibility: MeterVisibility) {
        feed.visibilityChanged(visibility)
    }
    """)

    private static let delegate = Wiring("the app tells it so, and both headers it stands", "AppDelegate.swift", """
        self?.holdPrompt?.visibilityChanged($0)

        holdPrompt?.onStanding = { [weak glance, weak mainWindow] in
            glance?.holdPromptStands(at: $0)
            mainWindow?.holdPromptStands($0 != nil)
        }

        self.holdPrompt = holdPrompt
        workspaceWatch = watchWorkspace()
    """)

    // MARK: What the person's second starts at, and what a click is judged by

    private static let second = Wiring("the feed can ask how old a press is, and each turn's end draws", controller, """
        feed.pressAge = { [turns] in turns.pressAge }
        turns.onEnd = { [weak self] in self?.draw() }

        window.onEvent = { [turns] in turns.saw($0) }
    """)

    private static let drawing = Wiring("the feed is told once what changed is drawn, and not before", controller, """
    private func draw() {
        guard feed.awaitsDrawing, let window = made?.window, window.isVisible else { return }
        fit()
        window.displayIfNeeded()
        CATransaction.flush()
        feed.windowDrew()
    }
    """)

    private static let events = Wiring("each event of the window's is seen before it is handled", window, """
    override func sendEvent(_ event: NSEvent) {
        onEvent?(event)
        super.sendEvent(event)
    }
    """)

    private static let clicks = Wiring("a click is dated by its event, and the turns by the same clock", turns, """
    var pressAge: Int64 {
        time.age(at: Self.now)
    }

    private static var now: TimeInterval {
        ProcessInfo.processInfo.systemUptime
    }

    func saw(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown: time.buttonWentDown(at: event.timestamp)
        case .leftMouseUp: time.buttonWentUp()
        default: break
        }
    }
    """)

    private static let turnEnds = Wiring("the end of each turn is seen, and when the main thread waits", turns, """
    func start() {
        time = HoldPressTime(at: Self.now)
        guard observer == nil else { return }
        let activities: CFRunLoopActivity = [.beforeWaiting, .afterWaiting, .exit]
        let made = CFRunLoopObserverCreateWithHandler(nil, activities.rawValue, true, .max) { [weak self] _, activity in
            MainActor.assumeIsolated {
                self?.reached(activity)
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), made, .commonModes)
        observer = made
    }

    private func reached(_ activity: CFRunLoopActivity) {
        if activity == .afterWaiting {
            time.threadWoke(at: Self.now)
            return
        }
        onEnd?()
        if activity == .beforeWaiting {
            time.threadWaits(at: Self.now, isButtonDown: NSEvent.pressedMouseButtons & 1 == 1)
        }
    }
    """)

    /// An observer that is stopped and not forgotten would never be made again, and no later hold could be answered.
    private static let stops = Wiring("the turns stop with the window, and start again with the next", turns, """
    func stop() {
        observer.map(CFRunLoopObserverInvalidate)
        observer = nil
    }
    """)

    // MARK: Where it stands, and where clicks land

    private static let level = Wiring("its level is set after what would set another", window, """
        contentView = content
        isFloatingPanel = true
        level = Self.promptLevel
    """)

    private static let place = Wiring("it stands under the item, as high as what it shows is now", controller, """
    private func place(_ size: CGSize) -> CGRect {
        HoldPlacement.frame(
            size: size,
            item: statusItem.buttonFrameOnScreen,
            active: NSScreen.main.map(GlanceScreen.init),
            screens: NSScreen.screens.map(GlanceScreen.init)
        )
    }

    private static func contentHeight(in hosting: NSHostingController<HoldPromptRootView>) -> CGFloat {
        hosting.view.layoutSubtreeIfNeeded()
        return hosting.sizeThatFits(in: CGSize(width: HoldWindow.width, height: .greatestFiniteMagnitude))
            .height.rounded(.up)
    }
    """)

    private static let changes = Wiring("it does as the feed says, and keeps its height where told", controller, """
        feed.onChange = { [weak self] in self?.follow($0) }

        case .show: show()
        case .redraw: fit()
        case .close: close()

    private func fit() {
        guard let (window, hosting) = made, window.isVisible else { return }
        let content = Self.contentHeight(in: hosting)
        let height = feed.keepsHeight ? max(content, window.frame.height) : content
        let frame = GlancePlacement.resized(window.frame, toHeight: height)
        if frame != window.frame {
            window.setFrame(frame, display: true)
            onStanding?(frame)
        }
        window.invalidateShadow()
    }

    private func close() {
        turns.stop()
        made?.window.orderOut(nil)
        onStanding?(nil)
    }
    """)

    private static let activation = Wiring("a click in it presses, though it is never the key window", controller, """
        })
        .environment(\\.sightDemoNotice, StatusItemText.demoModeNotice)
        .allowsWindowActivationEvents(true)
    }
    """)

    private static let under = Wiring("under it is a level under it", "GlancePanel.swift", """
    func stands(underPrompt isUnder: Bool) {
        level = isUnder ? NSWindow.Level(rawValue: HoldPromptWindow.promptLevel.rawValue - 1) : .popUpMenu
    }
    """)

    private static let glance = Wiring("Glance stands beside it and under it", "GlanceController.swift", """
    func holdPromptStands(at frame: CGRect?) {
        holdPrompt = frame
        guard toggle.isOpen, let panel = shown?.panel, panel.isVisible else { return }
        panel.stands(underPrompt: frame != nil)
        let beside = GlancePlacement.beside(frame, panel.frame, screens: NSScreen.screens.map(GlanceScreen.init))
        if beside != panel.frame {
            panel.setFrame(beside, display: true)
        }
    }

        let own = GlancePlacement.frame(size: size, item: item, click: click, screens: screens)
        panel.stands(underPrompt: holdPrompt != nil)
        panel.setFrame(GlancePlacement.beside(holdPrompt, own, screens: screens), display: true)
    """)
}
