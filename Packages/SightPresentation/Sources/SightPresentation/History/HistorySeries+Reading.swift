// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightUI
import SightVitals

/// What a chart asks the metrics store for: a range of time at one tier.
public struct HistoryRequest: Sendable, Hashable {
    /// The range of time.
    public let range: DateInterval

    /// The tier.
    public let resolution: HistoryResolution

    /// Makes a request.
    public init(range: DateInterval, resolution: HistoryResolution) {
        self.range = range
        self.resolution = resolution
    }
}

/// Which tier of the store each range reads, and the fall-back to a coarser one (M1-13 plan §2).
///
/// | Range | Tier | Buckets |
/// |---|---|---|
/// | 1 h | the sampler's own readings; minutes only for the part of the hour before the sampler's | up to 61 |
/// | 24 h | minutes | 1,441 or 1,442 |
/// | 7 d | quarter hours | 673 or 674 |
/// | 30 d | quarter hours | 2,881 or 2,882 |
///
/// Each asks for its window and one bucket before it, so its line reaches the left edge, and all fit one read of the
/// store (10,000 buckets). A read the store refuses as too large is asked again at the next coarser tier.
public extension HistorySeries {
    /// The tier a range reads first: minutes for an hour and a day, quarter hours for a week and thirty days.
    static func resolution(for range: ChartRange) -> HistoryResolution {
        switch range {
        case .lastHour, .last24Hours: .minute
        case .last7Days, .last30Days: .quarterHour
        }
    }

    /// The next coarser tier, or `nil` after hours.
    static func coarser(than resolution: HistoryResolution) -> HistoryResolution? {
        switch resolution {
        case .minute: .quarterHour
        case .quarterHour: .hour
        case .hour: nil
        }
    }

    /// What to ask the store for a chart over a range that ends now: its window and one bucket before it, at the
    /// range's tier. `nil` at 1 h when every tail reaches back to the window's start, so nothing needs reading.
    static func request(for range: ChartRange, now: Date, tails: [HistoryTail]) -> HistoryRequest? {
        let window = range.window(endingAt: now)
        if range == .lastHour, !tails.isEmpty, tails.allSatisfy({ $0.reaches(window.start, at: now) }) {
            return nil
        }
        let resolution = resolution(for: range)
        return HistoryRequest(
            range: DateInterval(start: window.start.addingTimeInterval(-resolution.interval), end: now),
            resolution: resolution
        )
    }

    /// Reads a chart's history through `fetch`, which asks the store, and falls back to the next coarser tier while
    /// the store refuses the range as too large. Every metric gets an answer: its history, or why there is none. A
    /// metric the store left out, an error that is not the store's, and a range too large at every tier are a failed
    /// read. Nothing here reads a clock, logs or retries a failure.
    static func read(
        _ request: HistoryRequest,
        of metrics: [MetricID],
        using fetch: (HistoryRequest) async throws -> [MetricID: RecordedHistory]
    ) async -> [MetricID: StoredHistory] {
        let every = { (answer: StoredHistory) in
            Dictionary(metrics.map { ($0, answer) }, uniquingKeysWith: { first, _ in first })
        }
        var request = request
        while true {
            do {
                let histories = try await fetch(request)
                return Dictionary(
                    metrics.map { ($0, histories[$0].map(StoredHistory.recorded) ?? .readFailed) },
                    uniquingKeysWith: { first, _ in first }
                )
            } catch HistoryReadError.rangeTooLarge {
                guard let coarser = coarser(than: request.resolution) else { return every(.readFailed) }
                request = HistoryRequest(range: request.range, resolution: coarser)
            } catch HistoryReadError.unavailable {
                return every(.unavailable)
            } catch {
                return every(.readFailed)
            }
        }
    }

    /// Reads a chart's history from a provider, as `read(_:of:using:)` does.
    static func read(
        _ request: HistoryRequest,
        of metrics: [MetricID],
        from provider: some VitalsHistoryProvider
    ) async -> [MetricID: StoredHistory] {
        await read(request, of: metrics) { request in
            try await provider.history(of: metrics, in: request.range, resolution: request.resolution)
        }
    }
}
