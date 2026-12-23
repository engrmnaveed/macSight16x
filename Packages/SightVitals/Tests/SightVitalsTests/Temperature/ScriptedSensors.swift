// SPDX-License-Identifier: Apache-2.0

@testable import SightVitals
import Synchronization

/// A made-up sensor: the name it is listed under, if any, and the temperature it gives, if any.
struct MadeUpSensor {
    var name: String?
    var celsius: Double?

    init(_ name: String?, _ celsius: Double?) {
        self.name = name
        self.celsius = celsius
    }
}

/// A HID event system with made-up sensors, which notes everything it is asked for: what services must match, every
/// property, and for every value the sensor's name, the kind of event and the field.
final class ScriptedSensors: Sendable {
    struct Value: Hashable {
        let sensor: String?
        let eventType: Int64
        let field: Int32
    }

    struct Asked {
        var matching: [[String: Int]] = []
        var properties: [String] = []
        var values: [Value] = []
    }

    private struct State {
        var sensors: [MadeUpSensor]?
        /// Which list the sensors belong to. A service of an earlier list gives nothing any more.
        var list = 0
        var asked = Asked()
    }

    private let state: Mutex<State>

    /// Lists these sensors, or gives no list at all when `nil`.
    init(_ sensors: [MadeUpSensor]?) {
        state = Mutex(State(sensors: sensors))
    }

    /// Everything asked for so far.
    var asked: Asked {
        state.withLock { $0.asked }
    }

    /// Lists other sensors from now on, or gives no list. The services handed out before are gone, as when their
    /// driver has gone.
    func replace(with sensors: [MadeUpSensor]?) {
        state.withLock { state in
            state.sensors = sensors
            state.list += 1
        }
    }

    /// Changes what the listed sensors give. The services handed out before go on.
    func change(_ body: (inout MadeUpSensor) -> Void) {
        state.withLock { state in
            state.sensors = state.sensors.map { sensors in
                sensors.map { sensor in
                    var changed = sensor
                    body(&changed)
                    return changed
                }
            }
        }
    }

    /// The system as a source sees it.
    var find: HIDEventSystem.Finder {
        { [self] matching in
            let (list, sensors) = state.withLock { state in
                state.asked.matching.append(matching)
                return (state.list, state.sensors)
            }
            return sensors?.enumerated().map { service(at: $0.offset, in: list, named: $0.element.name) }
        }
    }

    private func service(at index: Int, in list: Int, named name: String?) -> HIDService {
        HIDService(
            text: { [self] property in
                state.withLock { state in
                    state.asked.properties.append(property)
                    return state.list == list ? name : nil
                }
            },
            value: { [self] eventType, field in
                state.withLock { state in
                    state.asked.values.append(Value(sensor: name, eventType: eventType, field: field))
                    return state.list == list ? state.sensors?[index].celsius : nil
                }
            }
        )
    }
}

/// Made-up sensors in the shape spike S2 recorded: how many of each name, which of them give nonsense, and one that
/// gives nothing. No value comes from a real Mac.
enum TemperatureFixtures {
    /// Fourteen names, each listed three times: 40 to 53 degrees, so the hottest is 53 and the average 46.5.
    static let die = (0 ..< 3).flatMap { _ in (1 ... 14).map { MadeUpSensor("PMU tdie\($0)", 39 + Double($0)) } }
    static let battery = [24, 24.5, 25, 25.5, 26, 24].map { MadeUpSensor("gas gauge battery", $0) }
    static let ssd = [MadeUpSensor("NAND CH0 temp", 31)]

    /// Sensors nothing may read: names that say nothing the project knows, names close to one it does, and none.
    static let others = (0 ..< 3).flatMap { _ in (1 ... 8).map { MadeUpSensor("PMU tdev\($0)", -9000) } } + [
        MadeUpSensor("PMU tcal", 50), MadeUpSensor("PMU tcal", 50), MadeUpSensor("PMU tcal", 50),
        MadeUpSensor("PMU tdie", 99), MadeUpSensor("PMU tdie1 spare", 99), MadeUpSensor("NAND CH1 temp", 99),
        MadeUpSensor("Made-up keyboard", 99), MadeUpSensor(nil, 99), MadeUpSensor(nil, nil),
    ]

    /// Every sensor of the made-up Mac.
    static let all = others + die + battery + ssd

    /// Every state a source can meet: each part's sensors as they are, giving nothing, zero, or a figure far below or
    /// far above any real one, and missing, in every combination, always beside the sensors nothing may read; then an
    /// empty list, and no list. A source may ask for something only because something else is missing or odd, so a test
    /// that notes what is asked for goes through all of these.
    static let everyState: [[MadeUpSensor]?] = [die, battery, ssd].reduce([others]) { states, part in
        let odd: [Double?] = [nil, 0, -9000, 9000]
        let variants = [part] + odd.map { celsius in part.map { MadeUpSensor($0.name, celsius) } } + [[]]
        return states.flatMap { state in variants.map { state + $0 } }
    } + [[], nil]
}
