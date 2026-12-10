// SPDX-License-Identifier: Apache-2.0

import SightCore

/// One JSON value as the structural pass read it: the strict reader's value (`DataFileNode` in SightCore), under the
/// name the registry's reader and its tests use.
typealias JSONNode = DataFileNode

/// One member of a JSON object: the strict reader's member (`DataFileMember` in SightCore), under the name the
/// registry's reader and its tests use.
typealias JSONMember = DataFileMember
