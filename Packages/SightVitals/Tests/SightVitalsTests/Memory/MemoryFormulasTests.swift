// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

struct MemoryFormulasTests {
    typealias Fixture = MemoryFixtures

    private func readings(
        _ snapshot: MemorySnapshot = Fixture.typical,
        pressure: Observed<MemoryPressure> = .known(.normal)
    ) -> MetricReadings {
        MemoryFormulas.readings(from: snapshot, pressure: pressure)
    }

    private func reading(_ name: MetricName, in readings: MetricReadings) -> Observed<Double>? {
        readings[MetricID(name)]
    }

    // MARK: - Formulas

    @Test func `each figure follows its formula, page counter by page counter`() {
        let readings = readings()
        // used = physical − (free_count − speculative_count + external_page_count) × p
        //      = (1,048,576 − (20,000 − 1,000 + 300,000)) pages
        #expect(reading(MemoryMetric.used, in: readings) == Fixture.bytes(pages: 729_576))
        // app = (internal_page_count − purgeable_count) × p
        #expect(reading(MemoryMetric.app, in: readings) == Fixture.bytes(pages: 490_000))
        // wired = wire_count × p
        #expect(reading(MemoryMetric.wired, in: readings) == Fixture.bytes(pages: 100_000))
        // compressed = compressor_page_count × p
        #expect(reading(MemoryMetric.compressed, in: readings) == Fixture.bytes(pages: 50000))
        // cached = (external_page_count + purgeable_count) × p
        #expect(reading(MemoryMetric.cached, in: readings) == Fixture.bytes(pages: 310_000))
        // free = (free_count − speculative_count) × p
        #expect(reading(MemoryMetric.free, in: readings) == Fixture.bytes(pages: 19000))
        // used share = used ÷ physical memory
        #expect(reading(MemoryMetric.usedShare, in: readings) == .known(729_576.0 / 1_048_576.0))
        #expect(reading(MemoryMetric.swapUsed, in: readings) == .known(805_306_368))
        #expect(reading(MemoryMetric.swapTotal, in: readings) == .known(2_147_483_648))
        #expect(reading(MemoryMetric.pressure, in: readings) == .known(0))
    }

    @Test func `the parts add up as the formulas say`() throws {
        let readings = readings()
        func value(_ name: MetricName) throws -> Double {
            guard case let .known(value) = reading(name, in: readings) else {
                throw MemoryTestFailure.missing(name.text)
            }
            return value
        }
        let page = Double(Fixture.pageSize)
        let pages = Fixture.pages

        // App memory and cached files split the anonymous and file-backed pages between them.
        #expect(try value(MemoryMetric.app) + value(MemoryMetric.cached)
            == Double(pages.internalPageCount + pages.externalPageCount) * page)
        // Used, free and cached cover physical memory, with purgeable pages in both used and cached, as Activity
        // Monitor counts them. Speculative pages are in cached alone.
        #expect(try value(MemoryMetric.used) + value(MemoryMetric.free) + value(MemoryMetric.cached)
            == Double(Fixture.physicalMemory) + Double(pages.purgeableCount) * page)
        // Used is app, wired and compressed memory plus the rest: physical pages in none of the counted lists, plus
        // purgeable pages. Anonymous and file-backed pages are the active and inactive lists with the speculative
        // pages, which `free_count` also holds.
        let listed = pages.freeCount + pages.wireCount + pages.internalPageCount + pages.externalPageCount
            - pages.speculativeCount + pages.compressorPageCount
        let rest = Double(Fixture.physicalPages - listed + pages.purgeableCount) * page
        #expect(try value(MemoryMetric.used)
            == value(MemoryMetric.app) + value(MemoryMetric.wired) + value(MemoryMetric.compressed) + rest)
        #expect(try value(MemoryMetric.usedShare) == value(MemoryMetric.used) / Double(Fixture.physicalMemory))
    }

    @Test func `every metric is read, and no reading claims more than the source covers`() {
        let all = Set(MemoryMetric.all.map { MetricID($0) })
        for snapshot in [Fixture.typical, Fixture.swapMissing, Fixture.with { $0.purgeableCount = 600_000 }] {
            for pressure in [Observed<MemoryPressure>.unknown(.notReported), .known(.critical)] {
                let readings = readings(snapshot, pressure: pressure)
                #expect(Set(readings.keys) == all)
                #expect(Fixture.capabilities.contradictions(in: readings).isEmpty)
            }
        }
    }

    // MARK: - Missing figures

    @Test func `missing swap leaves swap unknown and everything else known`() {
        let readings = readings(Fixture.swapMissing)
        #expect(reading(MemoryMetric.swapUsed, in: readings) == .unknown(.notReported))
        #expect(reading(MemoryMetric.swapTotal, in: readings) == .unknown(.notReported))
        for name in MemoryMetric.all where name != MemoryMetric.swapUsed && name != MemoryMetric.swapTotal {
            #expect(reading(name, in: readings)?.isKnown == true, "\(name.text)")
        }
    }

    @Test func `no swap set up is a known zero, not a missing figure`() {
        var snapshot = Fixture.typical
        snapshot.swap = .known(MemorySnapshot.Swap(total: 0, used: 0))
        let readings = readings(snapshot)
        #expect(reading(MemoryMetric.swapUsed, in: readings) == .known(0))
        #expect(reading(MemoryMetric.swapTotal, in: readings) == .known(0))
    }

    @Test(arguments: [
        (MemoryPressure.normal, 0.0),
        (.warning, 1.0),
        (.critical, 2.0),
    ])
    func `each pressure level is its state number`(level: MemoryPressure, state: Double) {
        let readings = readings(pressure: .known(level))
        #expect(reading(MemoryMetric.pressure, in: readings) == .known(state))
        #expect(Fixture.capabilities.contradictions(in: readings).isEmpty)
    }

    @Test func `pressure not yet reported is unknown, never normal`() {
        let readings = readings(pressure: .unknown(.notReported))
        #expect(reading(MemoryMetric.pressure, in: readings) == .unknown(.notReported))
    }

    // MARK: - Counts that do not fit

    @Test func `more purgeable than anonymous pages leaves app memory unknown, not zero`() {
        let readings = readings(Fixture.with { $0.purgeableCount = 600_000 })
        #expect(reading(MemoryMetric.app, in: readings) == .unknown(.notReported))
        #expect(reading(MemoryMetric.used, in: readings)?.isKnown == true)
    }

    @Test func `more speculative than free pages leaves free and used memory unknown, not zero`() {
        let readings = readings(Fixture.with { $0.speculativeCount = 30000 })
        #expect(reading(MemoryMetric.free, in: readings) == .unknown(.notReported))
        #expect(reading(MemoryMetric.used, in: readings) == .unknown(.notReported))
        #expect(reading(MemoryMetric.usedShare, in: readings) == .unknown(.notReported))
    }

    @Test func `speculative pages leave used once, as free and file-backed pages`() {
        let few = readings(Fixture.typical)
        let many = readings(Fixture.with { $0.speculativeCount = 15000 })
        // 14,000 more speculative pages are 14,000 fewer free pages: used grows by them, as they are counted in
        // file-backed pages too, and cached does not change.
        guard case let .known(usedFew) = reading(MemoryMetric.used, in: few),
              case let .known(usedMany) = reading(MemoryMetric.used, in: many)
        else {
            Issue.record("Used was not known.")
            return
        }
        #expect(usedMany - usedFew == Double(14000 * Fixture.pageSize))
        #expect(reading(MemoryMetric.cached, in: many) == reading(MemoryMetric.cached, in: few))
    }

    @Test func `free and file-backed pages beyond physical memory leave used and its share unknown`() {
        let readings = readings(Fixture.with { $0.externalPageCount = 1_040_000 })
        #expect(reading(MemoryMetric.used, in: readings) == .unknown(.notReported))
        #expect(reading(MemoryMetric.usedShare, in: readings) == .unknown(.notReported))
        #expect(reading(MemoryMetric.cached, in: readings)?.isKnown == true)
    }

    @Test func `a count too large to turn into bytes is unknown, not wrapped`() {
        let readings = readings(Fixture.with { $0.wireCount = UInt64.max / 2 })
        #expect(reading(MemoryMetric.wired, in: readings) == .unknown(.notReported))
        #expect(reading(MemoryMetric.compressed, in: readings)?.isKnown == true)
    }

    @Test func `no physical memory leaves the share unknown`() {
        var snapshot = Fixture.typical
        snapshot.physicalMemory = 0
        snapshot.pages = MemorySnapshot.Pages(
            freeCount: 0,
            speculativeCount: 0,
            wireCount: 0,
            internalPageCount: 0,
            externalPageCount: 0,
            purgeableCount: 0,
            compressorPageCount: 0
        )
        let readings = readings(snapshot)
        #expect(reading(MemoryMetric.used, in: readings) == .known(0))
        #expect(reading(MemoryMetric.usedShare, in: readings) == .unknown(.notReported))
    }
}

/// A figure a test needed was not known.
enum MemoryTestFailure: Error {
    case missing(String)
}
