// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightVitals
import Testing

/// The per-process sampler's two owners (docs/engineering/vitals/processes.md §6): it runs while the main window or
/// Glance is open, in every order of the two opening and closing, and quitting stops it within its limit whichever is
/// open. Nothing here reads this Mac: the per-process sampler is stood in for.
extension VitalsWiringLiveTests {
    /// What opens and closes: the main window (its System feed made and closed) and Glance.
    enum Step: CaseIterable, CustomStringConvertible {
        case windowOpens, windowCloses, glanceOpens, glanceCloses

        var description: String {
            switch self {
            case .windowOpens: "window opens"
            case .windowCloses: "window closes"
            case .glanceOpens: "Glance opens"
            case .glanceCloses: "Glance closes"
            }
        }
    }

    /// Every order of the window and Glance each opening once and then closing: six.
    nonisolated static let orders: [[Step]] = {
        let all: [[Step]] = permutations(of: Step.allCases)
        return all.filter { order in
            let index = { (step: Step) in order.firstIndex(of: step) ?? 0 }
            return index(.windowOpens) < index(.windowCloses) && index(.glanceOpens) < index(.glanceCloses)
        }
    }()

    nonisolated static func permutations<Element>(of elements: [Element]) -> [[Element]] {
        guard elements.count > 1 else { return [elements] }
        return elements.indices.flatMap { index in
            var rest = elements
            let first = rest.remove(at: index)
            return permutations(of: rest).map { [first] + $0 }
        }
    }

    /// Whether the window or Glance is open once `step` of `order` has been taken.
    static func isOpen(after step: Step, in order: [Step]) -> Bool {
        let done = order.prefix(through: order.firstIndex(of: step) ?? 0)
        let windowOpen = done.contains(.windowOpens) && !done.contains(.windowCloses)
        let glanceOpen = done.contains(.glanceOpens) && !done.contains(.glanceCloses)
        return windowOpen || glanceOpen
    }

    /// The per-process sampler runs while the window or Glance holds it, and stops only when neither does: after each
    /// step of every order, it runs exactly when one of them is open, and a run starts or ends only when that changes.
    /// Closing a window's feed or Glance twice changes nothing more.
    @Test(arguments: VitalsWiringLiveTests.orders)
    func `every order of the window and Glance opening and closing leaves the per-process sampler right`(
        order: [Step]
    ) async {
        let runs = CallCount()
        let began = Signal()
        let ended = Signal()
        let wiring = Self.liveWiring(
            factory: CallCount(),
            store: CallCount(),
            processes: Self.standInProcesses(runs: runs, began: began, ended: ended)
        )
        let board = AttentionBoard(provider: wiring.provider, processes: wiring.processes, now: wiring.now)
        wiring.start()
        let glance = wiring.makeGlanceFeed(board: board, meter: { nil }, refreshInterval: .seconds(3600))
        var window: SystemFeed?
        var started = 0
        for step in order {
            let wasRunning = wiring.isReadingProcesses
            switch step {
            case .windowOpens:
                window = wiring.makeSystemFeed(board: board, range: .hour)
            case .windowCloses:
                window?.close()
                window?.close()
            case .glanceOpens:
                await glance.open()
            case .glanceCloses:
                glance.close()
                glance.close()
            }
            let shouldRun = Self.isOpen(after: step, in: order)
            #expect(wiring.isReadingProcesses == shouldRun, "after \(step) in \(order)")
            if shouldRun, !wasRunning {
                started += 1
                await began.wait()
            } else if !shouldRun, wasRunning {
                await ended.wait()
            }
            #expect(runs.value == started, "after \(step) in \(order)")
        }
        // One run while the two overlap, two when one closes before the other opens.
        #expect(started == (Set(order.prefix(2)) == [.windowOpens, .glanceOpens] ? 1 : 2))
        #expect(await wiring.stop(within: .seconds(30)))
        #expect(runs.value == started)
    }

    /// Quitting with Glance open stops the per-process sampler too, within the two seconds the app waits, and Glance
    /// or a window opened once the wiring has stopped does not start it again.
    @Test func `quitting with Glance open stops the per-process sampler, and it does not start again`() async {
        let runs = CallCount()
        let began = Signal()
        let ended = Signal()
        let wiring = Self.liveWiring(
            factory: CallCount(),
            store: CallCount(),
            processes: Self.standInProcesses(runs: runs, began: began, ended: ended)
        )
        let board = AttentionBoard(provider: wiring.provider, processes: wiring.processes, now: wiring.now)
        wiring.start()
        let glance = wiring.makeGlanceFeed(board: board, meter: { nil }, refreshInterval: .seconds(3600))
        await glance.open()
        await began.wait()
        #expect(await wiring.stop(within: .seconds(2)))
        await ended.wait()
        glance.close()
        await glance.open()
        let window = wiring.makeSystemFeed(board: board, range: .hour)
        #expect(!wiring.isReadingProcesses)
        // Stopping waits for every task the wiring started to end, so a run started after the first stop would have
        // been counted by the time the second returns.
        #expect(await wiring.stop(within: .seconds(2)))
        #expect(runs.value == 1)
        glance.close()
        window.close()
    }

    /// Nor can a per-process pass that does not return hold up quitting with Glance open.
    @Test func `stopping gives up on a per-process sampler that does not end, with Glance open`() async {
        let (held, release) = AsyncStream<Void>.makeStream()
        let began = Signal()
        let wiring = VitalsWiring(
            demo: nil,
            makeLiveSources: { [] },
            makeLiveProcesses: {
                LiveProcesses(provider: ScriptedProcesses(), run: {
                    began.fire()
                    await Task.detached { for await _ in held {} }.value
                })
            },
            storeSession: { _, _ in }
        )
        let board = AttentionBoard(provider: wiring.provider, processes: wiring.processes, now: wiring.now)
        wiring.start()
        let glance = wiring.makeGlanceFeed(board: board, meter: { nil }, refreshInterval: .seconds(3600))
        await glance.open()
        await began.wait()
        #expect(await wiring.stop(within: .milliseconds(200)) == false)
        release.finish()
        glance.close()
    }
}
