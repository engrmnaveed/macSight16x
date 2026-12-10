// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The registry's structural pass: the strict reader for data files in SightCore (`DataFileReader`), given the
/// registry's limits (`RegistryLimits.structure`), with each of its refusals put as the registry's own.
///
/// The reader reads JSON text strictly, as hostile input, before anything looks at what it means: RFC 8259 and
/// nothing looser, without recursion, refusing nesting deeper than `RegistryLimits.depth` and an object that names a
/// key twice, with strings, numbers and objects bounded too, so the time and memory it takes grow with the file's size
/// and no faster. The registry's reader (`AgentRegistry`) and its tests reach it through here.
enum StructuralPass {
    /// The one JSON value in `bytes`, or the reason it was refused: the reader's refusal, as the registry's case of the
    /// same name.
    static func read(_ bytes: [UInt8]) throws(RegistryRefusal) -> JSONNode {
        do throws(DataFileRefusal) {
            return try DataFileReader.read(bytes, limits: RegistryLimits.structure)
        } catch {
            throw RegistryRefusal(error)
        }
    }
}
