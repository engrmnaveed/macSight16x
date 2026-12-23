// SPDX-License-Identifier: Apache-2.0

/// What a request for the temperature source's capabilities has found so far: the named sensors that gave a
/// temperature, and those that have given none.
///
/// A name alone does not make a sensor worth counting on, since one Mac's sensor can be another's nonsense, and one
/// look alone does not make it worthless. So a request looks again at the silent ones before it answers.
struct TemperatureLook: Sendable {
    private(set) var answering: [TemperatureSensor] = []
    private(set) var silent: [TemperatureSensor] = []

    /// Whether every sensor found has given a temperature, so that another look would show nothing new.
    var isSettled: Bool {
        !answering.isEmpty && silent.isEmpty
    }

    /// This look and one more: at the sensors that have given nothing, or, when none has been found, at the list.
    func again(_ find: HIDEventSystem.Finder) -> TemperatureLook {
        var look = TemperatureLook(answering: answering)
        for sensor in answering.isEmpty && silent.isEmpty ? TemperatureSensor.named(from: find) : silent {
            if sensor.celsius() == nil {
                look.silent.append(sensor)
            } else {
                look.answering.append(sensor)
            }
        }
        return look
    }
}
