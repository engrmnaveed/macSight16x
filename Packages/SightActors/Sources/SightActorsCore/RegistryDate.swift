// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The day a registry file says it was updated: the day every kind of data file gives (`DataFileDate` in SightCore),
/// under the name the registry's reader and its callers use. It is shown to people and never compared with a clock:
/// the sequence alone orders files.
public typealias RegistryDate = DataFileDate
