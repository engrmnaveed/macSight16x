// SPDX-License-Identifier: Apache-2.0

import Foundation
import Metal
import SightCore
@testable import SightVitals
import Testing

/// Measures what one read of the GPU and thermal sources costs, and puts a short load on the GPU to see that the two
/// undocumented figures mean what their names say. It reads this Mac and keeps its GPU busy for a few seconds, so it
/// runs only when asked for:
///
///     SIGHT_MEASURE=gpu swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightVitals --filter GPUMeasurementTests
///
/// The results are printed; the figures in docs/engineering/vitals/gpu.md and thermal.md come from this test. Metal is
/// used to make the load, never to read anything.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "gpu"))
struct GPUMeasurementTests {
    static let context = SampleContext(time: .now, sincePrevious: nil, isContinuous: false)

    // MARK: - Cost

    /// Reads a second apart, as the sampler makes them, timed on the calling thread; and the sources' own reads in a
    /// row, timed for the whole process, since an actor's read may run on another thread.
    @Test func `one read costs little`() async throws {
        let find: DeviceRegistry.Finder = { DeviceRegistry.firstEntry(ofClass: $0) }
        try #require(GPUStatistics.read(from: find) != nil, "This Mac's GPU publishes no statistics.")
        var gpu: [MemoryCost.Cost] = []
        var thermal: [MemoryCost.Cost] = []
        for _ in 0 ..< 30 {
            try await Task.sleep(for: .seconds(1))
            gpu.append(MemoryCost.time { GPUStatistics.read(from: find) }.cost)
            thermal.append(MemoryCost.time { ProcessInfo.processInfo.thermalState }.cost)
        }
        let gpuSource = try await BatterySourceCostTests.measure(GPUSource())
        let thermalSource = try await BatterySourceCostTests.measure(ThermalSource())

        print("| Call | Calls | Mean wall time | Median | 99th percentile | Mean CPU time |")
        print("|---|---|---|---|---|---|")
        print(MemoryCost.row("GPU statistics, one read a second", gpu))
        print(MemoryCost.row("Thermal level, one read a second", thermal))
        print("| Reads in a row | CPU per read | Wall time per read | Share of one core at 1 s | at 5 s | at 60 s |")
        print("|---|---|---|---|---|---|")
        print(BatterySourceCostTests.row("GPU source, sample(context:)", gpuSource))
        print(BatterySourceCostTests.row("Thermal source, sample(context:)", thermalSource))
        // Under a thousandth of a core for the two, even at one read a second.
        #expect(gpuSource.cpu + thermalSource.cpu < 0.001)
    }

    // MARK: - What the figures mean

    /// The memory figure should rise by about what this test gives the GPU, and fall by about as much when it lets go:
    /// that settles that the figure is in bytes and is memory in use. The usage should rise while the GPU works.
    ///
    /// Both figures cover every app's use of the GPU, so other apps' use moves them too. Each comparison is therefore
    /// between two neighboring sets of reads, seconds apart, and never between the first and the last. The limits are
    /// wide: they show a figure in another unit, or one that does not follow the GPU, and not how exact it is. If
    /// another app takes or lets go of more than half the test's memory in those seconds, or keeps the GPU at its limit
    /// before the load begins, the test fails with the source right: run it again when the GPU is quieter.
    @Test func `both figures follow a load this test makes`() async throws {
        let source = GPUSource()
        let capabilities = await source.capabilities()
        try #require(capabilities == GPUSourceTests.both, "This Mac's GPU does not publish both figures.")
        let load = try GPULoad(megabytes: 512)

        let idle = try await Self.figures(source)
        try load.start()
        let busy = try await Self.figures(source, while: { try load.work() })
        load.stop()
        try await Task.sleep(for: .seconds(1))
        let after = try await Self.figures(source)

        let given = Double(load.bytes)
        let taken = (busy.memory - idle.memory) / given
        let letGo = (busy.memory - after.memory) / given
        print("| Usage before | during | after | Memory taken, over the load's | let go, over the load's |")
        print("|---|---|---|---|---|")
        print(String(
            format: "| %.0f%% | %.0f%% | %.0f%% | %.2f | %.2f |",
            idle.usage * 100, busy.usage * 100, after.usage * 100, taken, letGo
        ))
        #expect(busy.usage > idle.usage)
        #expect((0.5 ... 1.5).contains(taken))
        #expect((0.5 ... 1.5).contains(letGo))
    }

    /// The median of each figure over nine reads, a third of a second apart, with some work done before each.
    static func figures(
        _ source: GPUSource, while work: () throws -> Void = {}
    ) async throws -> (usage: Double, memory: Double) {
        var usage: [Double] = []
        var memory: [Double] = []
        for _ in 0 ..< 9 {
            let end = ContinuousClock.now + .milliseconds(333)
            try work()
            try await Task.sleep(until: end)
            let readings = try await source.sample(context: context)
            if case let .known(value)? = readings[GPUSourceTests.usage] {
                usage.append(value)
            }
            if case let .known(value)? = readings[GPUSourceTests.memory] {
                memory.append(value)
            }
        }
        return try (#require(median(usage)), #require(median(memory)))
    }

    static func median(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.sorted()[values.count / 2]
    }
}

/// Memory the GPU holds, and arithmetic over it for as long as the test asks.
final class GPULoad {
    private static let kernel = """
    #include <metal_stdlib>
    kernel void churn(device float *values [[buffer(0)]], uint index [[thread_position_in_grid]]) {
        float value = values[index] + 1.0;
        for (int step = 0; step < 256; step++) { value = metal::fma(value, 1.0001f, 0.5f); }
        values[index] = value;
    }
    """

    let bytes: Int
    private let queue: any MTLCommandQueue
    private let pipeline: any MTLComputePipelineState
    private var buffer: (any MTLBuffer)?

    init(megabytes: Int) throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        queue = try #require(device.makeCommandQueue())
        let library = try device.makeLibrary(source: Self.kernel, options: nil)
        pipeline = try device.makeComputePipelineState(function: #require(library.makeFunction(name: "churn")))
        bytes = megabytes << 20
    }

    /// Takes the memory and has the GPU touch all of it once.
    func start() throws {
        let memory: any MTLBuffer = try #require(
            pipeline.device.makeBuffer(length: bytes, options: .storageModePrivate)
        )
        buffer = memory
        try commit().waitUntilCompleted()
    }

    /// Hands the GPU another pass over the memory, and returns without waiting for it.
    func work() throws {
        for _ in 0 ..< 2 {
            _ = try commit()
        }
    }

    /// Waits for the work handed over, then lets go of the memory.
    func stop() {
        if let last = queue.makeCommandBuffer() {
            last.commit()
            last.waitUntilCompleted()
        }
        buffer = nil
    }

    private func commit() throws -> any MTLCommandBuffer {
        let commands = try #require(queue.makeCommandBuffer())
        let encoder = try #require(commands.makeComputeCommandEncoder())
        encoder.setComputePipelineState(pipeline)
        encoder.setBuffer(buffer, offset: 0, index: 0)
        encoder.dispatchThreads(
            MTLSize(width: bytes / MemoryLayout<Float>.stride, height: 1, depth: 1),
            threadsPerThreadgroup: MTLSize(width: pipeline.maxTotalThreadsPerThreadgroup, height: 1, depth: 1)
        )
        encoder.endEncoding()
        commands.commit()
        return commands
    }
}
