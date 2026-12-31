// SPDX-License-Identifier: Apache-2.0

import Foundation
import Observation
import SightCore
import SightExplain
import SightUI

/// One visit to B7. The timer starts before the shared reader is asked for its turn.
@MainActor
@Observable
final class SessionVisit {
    private let row: AgentRow.Identity
    private let origin: AgentsWording.Origin
    private weak var window: MainWindowState?
    let reads: DayReads
    private let browsers: BrowserSessions
    private let read: AgentsSource.Session
    @ObservationIgnored private var last = Masked<AgentSessionPageMaker>(nil)
    private var shown = Masked<AgentSessionPage>(nil)
    var page: AgentSessionPage? {
        shown.current
    }

    private(set) var unavailable: AgentsPage?

    init(
        _ row: AgentRow.Identity, _ origin: AgentsWording.Origin, window: MainWindowState, reads: DayReads,
        browsers: BrowserSessions, read: @escaping AgentsSource.Session
    ) {
        self.row = row
        self.origin = origin
        self.window = window
        self.reads = reads
        self.browsers = browsers
        self.read = read
    }

    func clear() {
        reads.beginAgain()
        last = Masked(nil)
        shown = Masked(nil)
        unavailable = nil
    }

    func leave() {
        clear()
        if window?.agentsRoute == .session(origin.id) {
            window?.goBack()
        }
    }

    func ask(
        now: @escaping @Sendable () -> Date, time: @escaping @Sendable () -> ContinuousClock.Instant,
        recording: RecordingNotice?, context: SentenceContext
    ) {
        let moment = now()
        let start = time()
        let edition = browsers.edition
        let identities = last.current?.identities ?? NetworkIdentities()
        reads.ask(at: moment) { [weak self, reads, read, origin, row, browsers] request in
            guard reads.begin(request) else { return }
            guard let reading = await read(origin.id, moment), edition.isCurrent,
                  reading.edition?.belongs(to: browsers) ?? (browsers.isSample && !edition.ids.contains(origin.id)),
                  origin.matches(reading.session)
            else {
                if reads.finish(request) {
                    self?.leave()
                }
                return
            }
            let maker = await Self.make(reading, at: moment, row: row, identities: identities, context: context)
            guard let self, reads.finish(request) else { return }
            if reads.isAnotherDate(now()) {
                leave()
            } else if time() - start >= AgentsFeed.readLimit {
                late(request, at: now(), recording)
            } else if !edition.isCurrent {
                leave()
            } else if let maker {
                last = Masked(maker, edition)
                show(maker.page(), recording)
            } else {
                leave()
            }
        } isLate: { [weak self] request in
            self?.late(request, at: now(), recording)
        }
    }

    @concurrent
    private static func make(
        _ reading: AgentSessionReading?, at moment: Date, row: AgentRow.Identity, identities: NetworkIdentities,
        context: SentenceContext
    ) async -> AgentSessionPageMaker? {
        guard let reading, !Task.isCancelled else { return nil }
        return AgentSessionPageMaker(reading, at: moment, id: row, identities: identities, context: context)
    }

    private func late(_ request: Int, at moment: Date, _ recording: RecordingNotice?) {
        guard reads.giveUp(request) else { return }
        if reads.isAnotherDate(moment) {
            leave()
        } else if let last = last.current {
            show(last.page(standingAt: moment), recording)
        } else {
            let why = recording.map { AgentsUnavailable(title: $0.title, detail: $0.detail) }
            unavailable = .unavailable(why ?? .notRead)
        }
    }

    private func show(_ value: AgentSessionPage, _ recording: RecordingNotice?) {
        unavailable = nil
        shown = Masked(recording.map {
            AgentSessionPage(id: row, header: value.header, notReadAgain: value.notReadAgain, notice: $0.line)
        } ?? value, last.edition)
    }
}
