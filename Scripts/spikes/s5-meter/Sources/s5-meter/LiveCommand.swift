// SPDX-License-Identifier: Apache-2.0

import AppKit
import os

/// `live`: a real status item, redrawn on a timer, that measures itself and quits.
enum LiveCommand {
    /// Time to let launch and the first draw settle before measuring.
    static let settleSeconds = 3.0
    /// Upper bound on a run, so it always quits within two minutes.
    static let maxSeconds = 110.0
    static let hardStopSeconds = 115.0

    @MainActor
    static func run(_ arguments: Arguments) {
        let style = ImageMode(rawValue: arguments.value("--style") ?? "template") ?? .template
        let interval = Double(arguments.value("--interval") ?? "1") ?? 1
        let seconds = min(Double(arguments.value("--seconds") ?? "60") ?? 60, maxSeconds)
        let stateName = arguments.value("--state") ?? "calm"
        let config = LiveRun.Config(
            style: style,
            interval: max(interval, 0),
            seconds: max(seconds, 1),
            fixedState: stateName == "cycle" ? nil : (MeterState(rawValue: stateName) ?? .calm),
            fade: arguments.flag("--fade"),
            text: arguments.flag("--text"),
            vary: arguments.flag("--vary"),
            skipUnchanged: arguments.flag("--skip-unchanged"),
            cache: arguments.flag("--cache"),
            labelEveryRedraw: arguments.flag("--label-every-redraw"),
            options: arguments.flag("--proposed") ? .proposed : .specified
        )
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        if arguments.flag("--all") {
            let showcase = ShowcaseRun(style: style, options: config.options, seconds: config.seconds)
            showcase.start()
            app.run()
            return
        }
        let run = LiveRun(config: config)
        run.start()
        app.run()
    }
}

/// Counts calls to the image drawing handlers, which may run wherever AppKit draws.
final class DrawCounter: Sendable {
    private struct State {
        var calls = 0
        var appearances: Set<String> = []
        var scales: Set<Int> = []
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    func record(appearance: String, scale: CGFloat) {
        state.withLock {
            $0.calls += 1
            $0.appearances.insert(appearance)
            $0.scales.insert(Int(scale.rounded()))
        }
    }

    func reset() {
        state.withLock { $0.calls = 0 }
    }

    var summary: (calls: Int, appearances: [String], scales: [Int]) {
        state.withLock { ($0.calls, $0.appearances.sorted(), $0.scales.sorted()) }
    }
}

/// Fake vitals: a fixed pseudo-random sequence, so every run draws the same thing.
struct FakeData {
    private var seed: UInt64 = 16

    mutating func next(_ upper: Int) -> Int {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Int((seed >> 33) % UInt64(upper + 1))
    }
}

@MainActor
final class LiveRun {
    struct Config {
        var style: ImageMode
        var interval: Double
        var seconds: Double
        /// nil cycles through every A1 state, eight seconds each.
        var fixedState: MeterState?
        var fade: Bool
        var text: Bool
        var vary: Bool
        var skipUnchanged: Bool
        /// Reuse one image object per distinct drawing instead of making a new one each time.
        var cache: Bool
        /// Set the accessibility label on every redraw, not only when it changes.
        var labelEveryRedraw: Bool
        var options: MeterOptions
    }

    static let cycleSeconds = 8.0
    /// Design system §8: a short cross-fade per cell, about 200 ms.
    static let fadeSeconds = 0.2
    static let fadeFrames = 6

    let config: Config
    private var item: NSStatusItem?
    private var overlay: NSImageView?
    private var model: MeterModel
    private var shownLevels: [Double]
    private var fakeData = FakeData()
    private var cycleIndex = 0
    private var valuePercent = 23
    private var timers: [Timer] = []
    private var fadeTimer: Timer?
    private var imageCache: [String: NSImage] = [:]
    private var accessibilityLabel = ""
    private var fadeFrame = 0

    private let counter = DrawCounter()
    private var redraws = 0
    private var skipped = 0
    private var framesSet = 0
    private var redrawNanoseconds: UInt64 = 0
    private var measureStart: UsageSnapshot?

    init(config: Config) {
        self.config = config
        let initial = (config.fixedState ?? .calm).model
        model = initial
        shownLevels = initial.cellLevels
    }

    func start() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.item = item
        if let button = item.button {
            if config.style == .hybrid {
                let overlay = NSImageView(frame: button.bounds)
                overlay.autoresizingMask = [.width, .height]
                overlay.imageScaling = .scaleNone
                overlay.imageAlignment = .alignCenter
                button.addSubview(overlay)
                self.overlay = overlay
            }
            if config.text {
                button.imagePosition = .imageLeading
            }
        }
        show(levels: model.cellLevels)

        schedule(after: LiveCommand.settleSeconds, repeats: false) { run in
            run.beginMeasuring()
        }
        schedule(after: LiveCommand.settleSeconds + config.seconds, repeats: false) { run in
            run.finish()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + LiveCommand.hardStopSeconds) {
            exit(3)
        }
    }

    private func beginMeasuring() {
        redraws = 0
        skipped = 0
        framesSet = 0
        redrawNanoseconds = 0
        counter.reset()
        measureStart = UsageSnapshot.now()
        if config.interval > 0 {
            schedule(after: config.interval, repeats: true) { run in
                run.tick()
            }
        }
        if config.fixedState == nil {
            schedule(after: Self.cycleSeconds, repeats: true) { run in
                run.cycleIndex = (run.cycleIndex + 1) % MeterState.allCases.count
                run.tick()
            }
        }
    }

    private func schedule(after seconds: Double, repeats: Bool, _ action: @escaping @MainActor (LiveRun) -> Void) {
        let timer = Timer(timeInterval: seconds, repeats: repeats) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                action(self)
            }
        }
        // Apple's guidance for repeating timers: allow at least 10% tolerance so wakeups coalesce.
        timer.tolerance = repeats ? seconds * 0.1 : 0
        RunLoop.main.add(timer, forMode: .common)
        timers.append(timer)
    }

    private func tick() {
        var next = (config.fixedState ?? MeterState.allCases[cycleIndex]).model
        if config.vary {
            next.cpu = fakeData.next(4)
            next.memory = 1 + fakeData.next(2)
            next.network = fakeData.next(4)
            next.agents = fakeData.next(4)
            valuePercent = fakeData.next(99)
        }
        if config.skipUnchanged, next == model {
            skipped += 1
            return
        }
        let from = shownLevels
        model = next
        redraws += 1
        if config.fade, from != next.cellLevels {
            startFade(from: from, to: next.cellLevels)
        } else {
            show(levels: next.cellLevels)
        }
    }

    private func startFade(from: [Double], to: [Double]) {
        fadeTimer?.invalidate()
        fadeFrame = 0
        let step = Self.fadeSeconds / Double(Self.fadeFrames)
        let timer = Timer(timeInterval: step, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.fadeFrame += 1
                let progress = Double(self.fadeFrame) / Double(Self.fadeFrames)
                let eased = progress * progress * (3 - 2 * progress)
                self.show(levels: zip(from, to).map { $0 + ($1 - $0) * eased })
                if self.fadeFrame >= Self.fadeFrames {
                    self.fadeTimer?.invalidate()
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        fadeTimer = timer
    }

    /// Builds the image (or images) for the current model and hands them to the status item.
    private func show(levels: [Double]) {
        let began = threadCPUNanoseconds()
        shownLevels = levels
        guard let button = item?.button else { return }
        switch config.style {
        case .template:
            button.image = image(levels, .template)
        case .colored:
            button.image = image(levels, .colored)
        case .hybrid:
            button.image = image(levels, .templateCells)
            overlay?.image = model.signal == .none ? nil : image(levels, .coloredSignal)
        }
        if config.text {
            let value = valuePercent < 10 ? "\u{2007}\(valuePercent)%" : "\(valuePercent)%"
            button.attributedTitle = NSAttributedString(string: value, attributes: [.font: Strip.valueFont])
        }
        let label = "S5 meter, \((config.fixedState ?? MeterState.allCases[cycleIndex]).title)"
        if label != accessibilityLabel || config.labelEveryRedraw {
            accessibilityLabel = label
            button.setAccessibilityLabel(label)
        }
        framesSet += 1
        redrawNanoseconds += threadCPUNanoseconds() - began
    }

    private func image(_ levels: [Double], _ part: ImagePart) -> NSImage {
        guard config.cache else {
            return MeterImage.make(model, levels: levels, part: part, options: config.options, counter: counter)
        }
        let key = "\(part.rawValue) \(model) \(levels)"
        if let cached = imageCache[key] {
            return cached
        }
        let made = MeterImage.make(model, levels: levels, part: part, options: config.options, counter: counter)
        imageCache[key] = made
        return made
    }

    private func finish() {
        let end = UsageSnapshot.now()
        timers.forEach { $0.invalidate() }
        fadeTimer?.invalidate()
        guard let start = measureStart else { exit(4) }
        let delta = UsageDelta(from: start, to: end)
        let drawn = counter.summary
        let button = item?.button
        let window = button?.window
        let visible = window?.occlusionState.contains(.visible) ?? false
        let perRedraw = redraws > 0 ? delta.cpuMilliseconds / Double(redraws) : 0
        let codePerRedraw = redraws > 0 ? Double(redrawNanoseconds) / 1e6 / Double(redraws) : 0

        func row(_ label: String, _ value: String) {
            print("  " + label.padding(toLength: 26, withPad: " ", startingAt: 0) + value)
        }
        print("S5 live run")
        row("style", config.style.rawValue + (config.options.alignment == .snapped ? ", proposed drawing" : ""))
        row("redraw interval", config.interval > 0 ? String(format: "%.0f s, tolerance %.1f s", config.interval, config.interval * 0.1) : "none (baseline)")
        row("state", config.fixedState?.rawValue ?? "cycle, \(Int(Self.cycleSeconds)) s each")
        row("fake data varies", config.vary ? "yes" : "no")
        row("cross-fade", config.fade ? "\(Self.fadeFrames) frames over \(Int(Self.fadeSeconds * 1000)) ms" : "no")
        row("value text", config.text ? "yes, as the button title" : "no")
        row("skip unchanged", config.skipUnchanged ? "yes" : "no")
        row("image cache", config.cache ? "yes, \(imageCache.count) images" : "no")
        row("accessibility label", config.labelEveryRedraw ? "set on every redraw" : "set when it changes")
        row("menu bar thickness", String(format: "%.0f pt", NSStatusBar.system.thickness))
        row("window backing scale", String(format: "%.0f", window?.backingScaleFactor ?? 0))
        row("button appearance", button?.effectiveAppearance.name.rawValue ?? "unknown")
        row("item visible", (item?.isVisible ?? false) ? "yes" : "no")
        row("window occlusion visible", visible ? "yes" : "no")
        row("seconds measured", String(format: "%.1f", delta.seconds))
        row("redraws", "\(redraws)" + (skipped > 0 ? " (\(skipped) ticks skipped, unchanged)" : ""))
        row("images set", "\(framesSet)")
        row("drawing handler calls", "\(drawn.calls), at scale \(drawn.scales.map(String.init).joined(separator: ", ")), appearance \(drawn.appearances.joined(separator: ", "))")
        row("CPU time", String(format: "%.1f ms, %.3f%% of one core", delta.cpuMilliseconds, delta.corePercent))
        row("CPU per redraw", String(format: "%.3f ms (%.3f ms in our code before the system draws)", perRedraw, codePerRedraw))
        row("wakeups per second", String(format: "%.2f (%llu idle, %llu interrupt)", delta.wakeupsPerSecond, delta.idleWakeups, delta.interruptWakeups))
        row("energy billed", String(format: "%.2f mW", delta.milliwatts))
        row("instructions", "\(delta.instructions)")
        print(String(
            format: "RESULT style=%@ interval=%.0f fade=%d text=%d vary=%d skip=%d cache=%d label=%d seconds=%.1f redraws=%d frames=%d handler=%d cpu_ms=%.1f core_pct=%.4f per_redraw_ms=%.3f code_ms=%.3f wakeups_s=%.2f mw=%.3f minstr=%.1f",
            config.style.rawValue, config.interval, config.fade ? 1 : 0, config.text ? 1 : 0, config.vary ? 1 : 0, config.skipUnchanged ? 1 : 0, config.cache ? 1 : 0, config.labelEveryRedraw ? 1 : 0,
            delta.seconds, redraws, framesSet, drawn.calls, delta.cpuMilliseconds, delta.corePercent, perRedraw, codePerRedraw,
            delta.wakeupsPerSecond, delta.milliwatts, Double(delta.instructions) / 1e6
        ))
        if let item {
            NSStatusBar.system.removeStatusItem(item)
        }
        exit(0)
    }
}
