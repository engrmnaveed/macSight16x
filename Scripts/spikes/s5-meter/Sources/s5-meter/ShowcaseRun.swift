// SPDX-License-Identifier: Apache-2.0

import AppKit

/// `live --all`: every A1 state as its own status item, side by side and still, so one
/// screenshot of the real menu bar shows them all. Quits by itself.
@MainActor
final class ShowcaseRun {
    let style: ImageMode
    let options: MeterOptions
    let seconds: Double
    private var items: [NSStatusItem] = []
    private let counter = DrawCounter()

    init(style: ImageMode, options: MeterOptions, seconds: Double) {
        self.style = style
        self.options = options
        self.seconds = seconds
    }

    func start() {
        let entries = Strip.allStates(withText: true)
        // A new status item goes to the left of the ones already there, so add them in
        // reverse to read left to right in A1 order.
        for entry in entries.reversed() {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            items.insert(item, at: 0)
            guard let button = item.button else { continue }
            let levels = entry.model.cellLevels
            switch style {
            case .template:
                button.image = MeterImage.make(entry.model, levels: levels, part: .template, options: options, counter: counter)
            case .colored:
                button.image = MeterImage.make(entry.model, levels: levels, part: .colored, options: options, counter: counter)
            case .hybrid:
                button.image = MeterImage.make(entry.model, levels: levels, part: .templateCells, options: options, counter: counter)
                if entry.model.signal != .none {
                    let overlay = NSImageView(frame: button.bounds)
                    overlay.autoresizingMask = [.width, .height]
                    overlay.imageScaling = .scaleNone
                    overlay.imageAlignment = .alignCenter
                    overlay.image = MeterImage.make(entry.model, levels: levels, part: .coloredSignal, options: options, counter: counter)
                    button.addSubview(overlay)
                }
            }
            if let text = entry.text {
                button.imagePosition = .imageLeading
                button.attributedTitle = NSAttributedString(string: text, attributes: [.font: Strip.valueFont])
            }
        }
        let names = entries.map { $0.text.map { "calm with \($0)" } ?? stateName($0.model) }
        print("Showing \(entries.count) status items, left to right: \(names.joined(separator: ", "))")
        print("Style \(style.rawValue)\(options.alignment == .snapped ? ", proposed drawing" : ""). Quits in \(Int(seconds)) s.")

        let timer = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.finish()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        DispatchQueue.main.asyncAfter(deadline: .now() + LiveCommand.hardStopSeconds) {
            exit(3)
        }
    }

    private func stateName(_ model: MeterModel) -> String {
        MeterState.allCases.first { $0.model == model }?.rawValue ?? "custom"
    }

    private func finish() {
        let visible = items.filter { $0.button?.window?.occlusionState.contains(.visible) ?? false }.count
        let drawn = counter.summary
        print("Items visible at the end: \(visible) of \(items.count)")
        print("Menu bar thickness \(Int(NSStatusBar.system.thickness)) pt; drawn at scale \(drawn.scales.map(String.init).joined(separator: ", ")); appearance \(drawn.appearances.joined(separator: ", "))")
        for item in items {
            NSStatusBar.system.removeStatusItem(item)
        }
        exit(0)
    }
}
