// SPDX-License-Identifier: Apache-2.0

/// What Glance shows: the strip with its header and footer, or a metric's dropdown in their place (A3 §2).
public enum GlanceContent: Sendable, Codable, Hashable {
    /// The header, the vitals strip and the footer.
    case strip(GlanceVitalsModel)
    /// A metric's dropdown, led by a back button.
    case dropdown(MetricDropdown)
}
