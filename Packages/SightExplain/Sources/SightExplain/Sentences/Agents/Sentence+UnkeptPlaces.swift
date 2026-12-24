// SPDX-License-Identifier: Apache-2.0

/// What stands where the places of an agent's session would, when none was kept: that it is Sight's doing, and why.
public extension Sentence {
    /// On the session's page, in place of the rows of "Talked to": "Sight treats Example Browser as a browser, so it
    /// doesn't keep where this session connected. Its times and amounts are kept."
    static func placesNotKept(_ why: UnkeptPlaces, of agent: Subject, context: SentenceContext) -> Sentence {
        switch why {
        case .treatedAsBrowser:
            let name = agent.agentPhrase(atStart: false, context: context)
            return Sentence(body: UnkeptPlacesKey.sessionTreatedAsBrowser.text(name))
        case .notToldInTime:
            return Sentence(body: UnkeptPlacesKey.startNotToldInTime.text())
        case .noReasonNow:
            return Sentence(body: UnkeptPlacesKey.sessionNotKept.text())
        }
    }

    /// What makes Sight treat the session's agent as a browser, for more detail than the page's sentence has: "macOS
    /// lists it as an app that opens web links." `nil` where Sight does not treat it as one.
    static func whyTreatedAsBrowser(_ why: UnkeptPlaces) -> Sentence? {
        switch why {
        case .treatedAsBrowser(.opensWebLinks): Sentence(body: UnkeptPlacesKey.opensWebLinks.text())
        case .treatedAsBrowser(.listedSignature): Sentence(body: UnkeptPlacesKey.listedSignature.text())
        case .notToldInTime, .noReasonNow: nil
        }
    }

    /// Under the agent's row in the list, whose count is of connections and not of services: "Sight treats Example
    /// Browser as a browser and doesn't keep where it connects."
    static func treatedAsBrowser(_ agent: Subject, context: SentenceContext) -> Sentence {
        Sentence(body: UnkeptPlacesKey.treatedAsBrowser.text(agent.agentPhrase(atStart: false, context: context)))
    }

    /// While some of the session's connections are recent: "Recent connections are shown in Network until ten minutes
    /// after they end."
    static var recentConnectionsInNetwork: Sentence {
        Sentence(body: UnkeptPlacesKey.recentInNetwork.text())
    }
}
