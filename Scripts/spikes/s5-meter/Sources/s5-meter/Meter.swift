// SPDX-License-Identifier: Apache-2.0

/// The fused signal that replaces the bottom-right four cells (design-system README §3).
enum Signal: String, Sendable, CaseIterable {
    case none
    /// Review waiting: a ring in `notice`.
    case ring
    /// Held: a pause in `warn`.
    case pause
    /// Stopped: an octagon in `danger`.
    case octagon
}

/// What the meter shows at one moment. Rows run top to bottom: CPU, memory, network, agents.
struct MeterModel: Sendable, Equatable {
    var cpu: Int
    var memory: Int
    var network: Int
    var agents: Int
    var signal: Signal = .none
    var agentsPaused = false
    var recording = false
    var protectionOff = false

    /// Lit cells per row, after the signal has taken the last two columns of rows 3 and 4.
    var litCounts: [Int] {
        let cap = signal == .none ? 4 : 2
        return [
            clamp(cpu, 4),
            clamp(memory, 4),
            clamp(network, cap),
            agentsPaused || protectionOff ? 0 : clamp(agents, cap),
        ]
    }

    /// 16 values in row order, 1 for a lit cell and 0 for an unlit one.
    var cellLevels: [Double] {
        litCounts.flatMap { count in (0 ..< 4).map { $0 < count ? 1.0 : 0.0 } }
    }

    private func clamp(_ value: Int, _ upper: Int) -> Int {
        min(max(value, 0), upper)
    }
}

/// The eight states on artboard A1, with the sample levels the mock-ups use
/// (screen-spec A1: CPU 23% is one cell, memory two, network two, agents three).
enum MeterState: String, Sendable, CaseIterable {
    case calm
    case busy
    case review
    case held
    case stopped
    case paused
    case recording
    case off

    var title: String {
        switch self {
        case .calm: "Calm"
        case .busy: "Busy"
        case .review: "Review waiting"
        case .held: "Held"
        case .stopped: "Stopped"
        case .paused: "Paused"
        case .recording: "Recording"
        case .off: "Protection off"
        }
    }

    var model: MeterModel {
        let calm = MeterModel(cpu: 1, memory: 2, network: 2, agents: 3)
        var model = calm
        switch self {
        case .calm:
            break
        case .busy:
            model = MeterModel(cpu: 4, memory: 3, network: 3, agents: 3)
        case .review:
            model.signal = .ring
        case .held:
            model.signal = .pause
        case .stopped:
            model.signal = .octagon
        case .paused:
            model.agentsPaused = true
        case .recording:
            model.recording = true
        case .off:
            model.protectionOff = true
        }
        return model
    }
}
