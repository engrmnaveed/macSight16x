// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Asking the sources what they can tell: when a run starts, and again whenever the answer may have changed
/// (docs/engineering/architecture.md §6.2).
extension VitalsSampler {
    // MARK: - While a run lasts

    /// Opens a run's line for the sources' requests, and notes every source to be asked.
    func beginAsking() -> SourceRequestLine {
        let line = SourceRequestLine()
        requestLine = line
        connected = []
        capabilityAsks = CapabilityAsks()
        askEverySource()
        return line
    }

    /// Closes the run's line: whatever a source still asks through it does nothing.
    func endAsking() {
        requestLine?.close()
        requestLine = nil
    }

    /// Notes every source to be asked again at the run loop's next pass.
    func askEverySource() {
        for id in order {
            capabilityAsks.want(id)
        }
    }

    /// Starts a request to each source that is waiting to be asked, each in its own task of the run, so a source
    /// that never answers holds only itself. A source's first request of a run is preceded by `connect(_:)`.
    func startAsks(at now: Duration, in group: inout DiscardingTaskGroup) {
        capabilityAsks.recheck(at: now)
        for id in capabilityAsks.start() {
            guard let source = sources[id], let requestLine else {
                capabilityAsks.finished(id)
                continue
            }
            let ask = nextAsk()
            let isFirst = connected.insert(id).inserted
            let requests = SourceRequests(of: id, on: requestLine)
            group.addTask {
                if isFirst {
                    await source.connect(requests)
                }
                let capabilities = await source.capabilities()
                await self.answered(id, ask: ask, with: capabilities, isFirst: isFirst)
            }
        }
    }

    private func answered(_ id: MetricSourceID, ask: Int, with capabilities: SourceCapabilities, isFirst: Bool) {
        // A run's first answer counts from the start, so the source's first read is at once, however long it took
        // to answer. A later answer takes effect from now.
        apply(capabilities, to: id, ask: ask, at: isFirst ? .zero : elapsed())
        capabilityAsks.finished(id)
        wakeIfSooner()
    }

    /// Acts on the sources' requests as they arrive, until the run is cancelled or its line is closed.
    func serveRequests(on line: SourceRequestLine) async {
        for await _ in line.arrivals {
            let changed = line.takeCapabilitiesChanged()
            for id in order where changed.contains(id) {
                capabilityAsks.want(id)
            }
            wakeIfSooner()
        }
    }

    // MARK: - At any time

    /// Asks a source again what it can tell, and reads it or stops reading it to match. Returns when its answer has
    /// been applied.
    public func refreshCapabilities(of id: MetricSourceID) async {
        guard let source = sources[id] else { return }
        let ask = nextAsk()
        let capabilities = await source.capabilities()
        apply(capabilities, to: id, ask: ask, at: elapsed())
        wakeIfSooner()
    }

    /// Asks every source again what it can tell, all at once, and returns when every answer has been applied. The
    /// sampler asks on its own when a run starts, after a late wakeup, when a source says its capabilities changed,
    /// and at a slow rate while a source is unavailable or failing; this is for a caller that knows of a change the
    /// sampler cannot see.
    public func refreshCapabilities() async {
        let asked = order.compactMap { id in sources[id].map { (id: id, ask: nextAsk(), source: $0) } }
        let found = await withTaskGroup(of: (MetricSourceID, SourceCapabilities).self) { group in
            for request in asked {
                group.addTask { await (request.id, request.source.capabilities()) }
            }
            var found: [MetricSourceID: SourceCapabilities] = [:]
            for await (id, capabilities) in group {
                found[id] = capabilities
            }
            return found
        }
        for request in asked {
            guard let capabilities = found[request.id] else { continue }
            apply(capabilities, to: request.id, ask: request.ask, at: elapsed())
        }
        wakeIfSooner()
    }
}
