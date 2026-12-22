// SPDX-License-Identifier: Apache-2.0

/// The names of the GPU source and of every metric it reads (docs/engineering/vitals/gpu.md).
///
/// A Mac with Apple silicon has one GPU, so no metric has an instance.
public enum GPUMetric {
    /// The Mac's GPU.
    public static let source: MetricSourceID = "gpu"

    /// How busy the GPU is, as a share from 0 to 1: the figure its driver reports. Only where the driver publishes it.
    public static let usage: MetricName = "gpu.usage"

    /// The memory the GPU is using, in bytes: the figure its driver reports. The GPU in Apple silicon has no memory of
    /// its own, so this is part of the Mac's memory, not an addition to it. Only where the driver publishes it.
    public static let memoryUsed: MetricName = "gpu.memory.used"
}
