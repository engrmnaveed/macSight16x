// SPDX-License-Identifier: Apache-2.0

/// The part of the product a log entry comes from: one category per package, and one each for the app, the network
/// filter and the helper. The raw value is the category name the unified log shows.
public enum LogCategory: String, Sendable, CaseIterable {
    /// The `SightCore` package.
    case core = "SightCore"
    /// The `SightIPC` package.
    case ipc = "SightIPC"
    /// The `SightActors` package, both its targets.
    case actors = "SightActors"
    /// The `SightNet` package.
    case net = "SightNet"
    /// The `SightPolicy` package.
    case policy = "SightPolicy"
    /// The `SightVitals` package.
    case vitals = "SightVitals"
    /// The `SightStore` package.
    case store = "SightStore"
    /// The `SightExplain` package.
    case explain = "SightExplain"
    /// The `SightCapture` package.
    case capture = "SightCapture"
    /// The `SightUI` package.
    case userInterface = "SightUI"
    /// The `SightDemo` package.
    case demo = "SightDemo"
    /// The `SightPresentation` package.
    case presentation = "SightPresentation"
    /// The `SightSampling` package.
    case sampling = "SightSampling"
    /// The `SightFlows` package.
    case flows = "SightFlows"
    /// The `SightUpdates` package.
    case updates = "SightUpdates"
    /// The app target.
    case app = "App"
    /// The network filter system extension.
    case networkFilter = "NetworkFilter"
    /// The root helper.
    case helper = "Helper"
}
