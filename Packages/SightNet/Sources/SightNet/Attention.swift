// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What the app wants a provider to look at most closely right now. It lives in `SightCore`, where the
/// process provider can take it too; this name keeps code that imports only `SightNet` working.
public typealias Attention = SightCore.Attention
