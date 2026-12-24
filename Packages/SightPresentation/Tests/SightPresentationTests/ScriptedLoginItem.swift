// SPDX-License-Identifier: Apache-2.0

@testable import SightPresentation

/// The login item as a test plays it. Nothing here reaches macOS: no test changes a login item of the Mac it runs on.
@MainActor
final class ScriptedLoginItem: LoginItemService {
    /// A call the model makes.
    enum Call: Hashable {
        case read
        case turnOn
        case turnOff
        case openSystemSettings
    }

    /// What macOS says now.
    var reading: LoginItemReading

    /// What macOS says after the item was turned on, or `nil` when that changes nothing.
    var afterTurningOn: LoginItemStatus? = .opensAtLogin

    /// What macOS says after the item was turned off, or `nil` when that changes nothing.
    var afterTurningOff: LoginItemStatus? = .off

    private(set) var calls: [Call] = []

    /// The calls whose next one waits until it is let go.
    private var held: Set<Call> = []
    private var waiting: [Call: CheckedContinuation<Void, Never>] = [:]
    private var watchers: [Call: CheckedContinuation<Void, Never>] = [:]

    init(_ status: LoginItemStatus, isInPlaceThatLasts: Bool = true) {
        reading = LoginItemReading(status: status, isInPlaceThatLasts: isInPlaceThatLasts)
    }

    // MARK: LoginItemService

    func read() async -> LoginItemReading {
        // What macOS says when it is asked, however late the answer comes.
        let answer = reading
        await answered(.read)
        return answer
    }

    func turnOn() async {
        await answered(.turnOn)
        say(afterTurningOn)
    }

    func turnOff() async {
        await answered(.turnOff)
        say(afterTurningOff)
    }

    func openSystemSettings() {
        calls.append(.openSystemSettings)
    }

    // MARK: Holding a call

    /// Has the next call of a kind wait until `letGo(_:)`.
    func hold(_ call: Call) {
        held.insert(call)
    }

    /// Returns once a held call waits.
    func began(_ call: Call) async {
        guard waiting[call] == nil else { return }
        await withCheckedContinuation { watchers[call] = $0 }
    }

    /// Lets a held call answer.
    func letGo(_ call: Call) {
        waiting.removeValue(forKey: call)?.resume()
    }

    private func answered(_ call: Call) async {
        calls.append(call)
        guard held.remove(call) != nil else { return }
        await withCheckedContinuation { continuation in
            waiting[call] = continuation
            watchers.removeValue(forKey: call)?.resume()
        }
    }

    private func say(_ status: LoginItemStatus?) {
        guard let status else { return }
        reading = LoginItemReading(status: status, isInPlaceThatLasts: reading.isInPlaceThatLasts)
    }
}
