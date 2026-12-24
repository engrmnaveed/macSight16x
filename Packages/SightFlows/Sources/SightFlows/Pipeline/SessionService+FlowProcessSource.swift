// SPDX-License-Identifier: Apache-2.0

import SightActorsSessions

/// The service that answers who is behind a process holds the records that the answer rests on, so the pipeline reads
/// both from the one actor (`FlowSessionFeed`).
extension SessionService: FlowProcessSource {}
