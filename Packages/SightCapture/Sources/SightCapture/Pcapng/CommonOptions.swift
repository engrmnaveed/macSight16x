// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The options every block may carry besides its own: comments, custom options and the ones not interpreted.
struct CommonOptions: Equatable {
    var comments: [ObservedString] = []
    var custom: [PcapngCustomOption] = []
    var others: [PcapngOption] = []
}
