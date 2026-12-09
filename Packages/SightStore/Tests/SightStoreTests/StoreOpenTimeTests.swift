// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore
import Testing

/// How long opening takes at full size. On demand only, with the full year:
///
///     SIGHT_MEASURE=store swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightStore --filter StoreOpenTimeTests
struct StoreOpenTimeTests {
    /// Opening checks the whole file, so its time grows with the file. Measured on a database of full size, written
    /// directly in the order the jobs write it: a year of hourly rows, a month of fifteen-minute rows and two days of
    /// minutes for 250 series. The file cache is warm: it cannot be emptied without administrator rights.
    @Test(.enabled(if: StoreMeasurementTests.fullRunRequested), .timeLimit(.minutes(30)))
    func `opening a database of full size`() async throws {
        let folder = try TemporaryFolder()
        let url = folder.file("Sight.sqlite")
        let database = try await SightDatabase.open(at: url)
        try await Self.writeFullSize(
            database.pool,
            series: 250,
            end: Int64(StoreFixture.midnight.timeIntervalSince1970)
        )
        database.close()
        try StoreMeasurementTests.report("full-size file: \(StoreMeasurementTests.size(url)) bytes")
        var times: [Duration] = []
        for _ in 0 ..< 5 {
            try await times.append(ContinuousClock().measure {
                let opened = try await SightDatabase.open(at: url)
                opened.close()
            })
        }
        times.sort()
        StoreMeasurementTests.report("open: median \(times[2]), max \(times[4]), first \(times.first ?? .zero)")
    }

    static func writeFullSize(_ pool: DatabasePool, series: Int, end: Int64) async throws {
        try await pool.write { connection in
            for id in 1 ... series {
                try connection.execute(
                    sql: "INSERT INTO metric_series (id, source, name, instance_kind, instance_index) "
                        + "VALUES (?, 'g', 'g', 1, ?)",
                    arguments: [id, id]
                )
            }
        }
        for dayStart in stride(from: end - 365 * 86400, to: end, by: 86400) {
            try await pool.write { connection in
                let quarter = try connection
                    .makeStatement(sql: "INSERT INTO metric_15m VALUES (?, ?, ?, ?, ?, ?, 15, 0, 0)")
                let hour = try connection
                    .makeStatement(sql: "INSERT INTO metric_1h VALUES (?, ?, ?, ?, ?, ?, 60, 0, 0)")
                let minute = try connection.makeStatement(sql: "INSERT INTO metric_1m VALUES (?, ?, ?, ?, ?, ?, 1, 0)")
                for id in Int64(1) ... Int64(series) {
                    for start in stride(from: dayStart, to: dayStart + 86400, by: 900) {
                        let values = StoreMeasurementTests.values(series: id, start: start)
                        if dayStart >= end - 31 * 86400 {
                            try quarter.execute(arguments: [id, start] + values)
                        }
                        if start % 3600 == 0 {
                            try hour.execute(arguments: [id, start] + values)
                        }
                    }
                    if dayStart >= end - 2 * 86400 {
                        for start in stride(from: dayStart, to: dayStart + 86400, by: 60) {
                            try minute.execute(arguments: [id, start] + StoreMeasurementTests.values(
                                series: id,
                                start: start
                            ))
                        }
                    }
                }
            }
        }
    }
}
