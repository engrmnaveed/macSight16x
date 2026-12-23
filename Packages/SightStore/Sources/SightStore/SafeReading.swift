// SPDX-License-Identifier: Apache-2.0

/// What a stored row was read as, and whether it holds a code this version does not know, as one a later version wrote
/// or a damaged row has (store.md §15.7). Where it does, the value is on the safe side: it says no more was observed
/// than is known.
struct SafeReading<Value> {
    let value: Value
    let hasUnknownCode: Bool
}
