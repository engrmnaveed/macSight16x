// SPDX-License-Identifier: Apache-2.0

@testable import SightVitals
import Synchronization

/// The kind of a service of the HID event system: its usage page and usage.
struct ServiceKind: Hashable {
    let usagePage: UInt32
    let usage: UInt32

    static let temperature = ServiceKind(usagePage: 0xFF00, usage: 5)
    static let keyboard = ServiceKind(usagePage: 1, usage: 6)
    static let pointer = ServiceKind(usagePage: 1, usage: 2)
}

/// A made-up sensor: the name it is listed under, if any, and the temperature it gives, if any. Or a made-up service of
/// another kind that says the same of itself.
struct MadeUpSensor {
    var name: String?
    var celsius: Double?
    var kind: ServiceKind
    /// Whether it has an identifier, as every sensor of the one Mac tried has.
    var isIdentified = true

    init(_ name: String?, _ celsius: Double?, kind: ServiceKind = .temperature) {
        self.name = name
        self.celsius = celsius
        self.kind = kind
    }
}

/// A HID event system with made-up sensors, which notes everything it is asked for: what services must match, what kind
/// each is checked for, every property, and for every value the sensor's name, the kind of event and the field.
///
/// It lists every service it has, whatever it was asked to match, as the real one would if it did not heed that.
final class ScriptedSensors: Sendable {
    struct Value: Hashable {
        let sensor: String?
        let eventType: Int64
        let field: Int32
    }

    struct Asked {
        var matching: [[String: Int]] = []
        var kinds: Set<ServiceKind> = []
        var properties: [String] = []
        var identifiers = 0
        var values: [Value] = []
        /// How many times a service was asked for a property, its identifier or a value before it was found to be a
        /// temperature sensor.
        var unchecked = 0

        /// Whether nothing at all was asked for.
        var isNothing: Bool {
            matching.isEmpty && kinds.isEmpty && properties.isEmpty && identifiers == 0 && values.isEmpty
        }
    }

    private struct State {
        var sensors: [MadeUpSensor]?
        /// Which list the sensors belong to. A service of an earlier list gives nothing any more.
        var list = 0
        var asked = Asked()
        /// How many services handed out are still held by someone.
        var held = 0
    }

    /// Goes with a service that was handed out, and is gone when nobody can ask it any more.
    private final class Lease: Sendable {
        let sensors: ScriptedSensors
        /// Whether the service has been found to be a temperature sensor.
        let isChecked = Atomic(false)

        init(of sensors: ScriptedSensors) {
            self.sensors = sensors
            sensors.state.withLock { $0.held += 1 }
        }

        deinit {
            sensors.state.withLock { $0.held -= 1 }
        }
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

    /// How many of the services handed out are still held.
    var held: Int {
        state.withLock { $0.held }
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

    /// Makes every sensor of this name give this temperature, or none.
    func set(_ name: String, to celsius: Double?) {
        change { $0.celsius = $0.name == name ? celsius : $0.celsius }
    }

    /// The system as a source sees it.
    var find: HIDEventSystem.Finder {
        { [self] matching in
            let (list, sensors) = state.withLock { state in
                state.asked.matching.append(matching)
                return (state.list, state.sensors)
            }
            return sensors?.enumerated().map { service(at: $0.offset, in: list, as: $0.element) }
        }
    }

    private func service(at index: Int, in list: Int, as sensor: MadeUpSensor) -> HIDService {
        let lease = Lease(of: self)
        let name = sensor.name
        let kind = sensor.kind
        // The same in every list, until the sensors are replaced: their driver then lists them as new.
        let identifier = sensor.isIdentified ? UInt64(list) << 32 | UInt64(index) : nil
        return HIDService(
            conforms: { [self] usagePage, usage in
                let asked = ServiceKind(usagePage: usagePage, usage: usage)
                state.withLock { _ = $0.asked.kinds.insert(asked) }
                if asked == kind, kind == .temperature {
                    lease.isChecked.store(true, ordering: .relaxed)
                }
                return asked == kind
            },
            text: { [self] property in
                state.withLock { state in
                    state.asked.properties.append(property)
                    state.asked.unchecked += lease.isChecked.load(ordering: .relaxed) ? 0 : 1
                    return state.list == list ? name : nil
                }
            },
            identifier: { [self] in
                state.withLock { state in
                    state.asked.identifiers += 1
                    state.asked.unchecked += lease.isChecked.load(ordering: .relaxed) ? 0 : 1
                }
                return identifier
            },
            value: { [self] eventType, field in
                state.withLock { state in
                    state.asked.values.append(Value(sensor: name, eventType: eventType, field: field))
                    state.asked.unchecked += lease.isChecked.load(ordering: .relaxed) ? 0 : 1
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
    static let numbered = (0 ..< 3).flatMap { _ in (1 ... 14).map { MadeUpSensor("PMU tdie\($0)", 39 + Double($0)) } }
    static let battery = [24, 24.5, 25, 25.5, 26, 24].map { MadeUpSensor("gas gauge battery", $0) }
    static let ssd = [MadeUpSensor("NAND CH0 temp", 31)]

    /// A keyboard and two pointers, one of which goes by a sensor's name. None of them may be asked for anything.
    static let inputDevices = [
        MadeUpSensor("Made-up keyboard", 99, kind: .keyboard), MadeUpSensor("Made-up pointer", 99, kind: .pointer),
        MadeUpSensor("PMU tdie1", 99, kind: .pointer),
    ]

    /// Sensors nothing may read: names that say nothing the project knows, names close to one it does, and none.
    static let others = (0 ..< 3).flatMap { _ in (1 ... 8).map { MadeUpSensor("PMU tdev\($0)", -9000) } } + [
        MadeUpSensor("PMU tcal", 50), MadeUpSensor("PMU tcal", 50), MadeUpSensor("PMU tcal", 50),
        MadeUpSensor("PMU tdie", 99), MadeUpSensor("PMU tdie1 spare", 99), MadeUpSensor("NAND CH1 temp", 99),
        MadeUpSensor(nil, 99), MadeUpSensor(nil, nil),
    ]

    /// Every service nothing may read a temperature from.
    static let unreadable = inputDevices + others

    /// Every sensor of the made-up Mac, among its other services.
    static let all = unreadable + numbered + battery + ssd

    /// Every state a source can meet: each part's sensors as they are, giving nothing, zero, or a figure far below or
    /// far above any real one, and missing, in every combination, always beside the services nothing may read; then an
    /// empty list, and no list. A source may ask for something only because something else is missing or odd, so a test
    /// that notes what is asked for goes through all of these.
    static let everyState: [[MadeUpSensor]?] = [numbered, battery, ssd].reduce([unreadable]) { states, part in
        let odd: [Double?] = [nil, 0, -9000, 9000]
        let variants = [part] + odd.map { celsius in part.map { MadeUpSensor($0.name, celsius) } } + [[]]
        return states.flatMap { state in variants.map { state + $0 } }
    } + [[], nil]
}
