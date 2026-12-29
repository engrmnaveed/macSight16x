// SPDX-License-Identifier: Apache-2.0

import SightFlows

/// What a stored row was read as, and whether it holds a code this version does not know, as one a later version wrote
/// or a damaged row has (store.md §15.7). Where it does, the value is on the safe side: it says no more was observed
/// than is known.
struct SafeReading<Value> {
    let value: Value
    let hasUnknownCode: Bool
}

/// Whether a code this version does not know was met while the facts of a row were read. Such a code costs the fact
/// that holds it and not the row: something that says no more than is known is read in its place. Anything else that
/// makes no sense is damage, and costs the row.
struct UnknownCodes {
    private(set) var wereMet = false

    /// A value, or another in its place where it holds such a code.
    mutating func read<Value>(
        _ value: @autoclosure () throws -> Value,
        otherwise: @autoclosure () throws -> Value
    ) throws -> Value {
        do {
            return try value()
        } catch FlowValueRefusal.unknownCode {
            wereMet = true
            return try otherwise()
        }
    }

    /// A fact, or one that is not known where its value or its reason is such a code.
    mutating func fact<Value>(
        _ fact: @autoclosure () throws -> FlowFact<Value>,
        otherwise reason: @autoclosure () throws -> UnknownCode = .notReported
    ) throws -> FlowFact<Value> {
        try read(fact(), otherwise: .unknown(reason()))
    }
}
