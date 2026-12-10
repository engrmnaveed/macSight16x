// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The sections after the classes, each read and checked once the sections it refers to have been.
extension TableDecoding {
    mutating func readSessions() throws(TableRefusal) -> [TableSession] {
        let sessions = try records(.sessions, TableSession.read)
        for session in sessions {
            try root(session.root, from: .sessions)
            for outer in session.outer {
                try root(outer, from: .sessions)
            }
        }
        try Self.ascending(.sessions, sessions.map(\.order))
        return sessions
    }

    mutating func readKnownNames() throws(TableRefusal) -> [TableKnownName] {
        let known = try records(.knownNames, TableKnownName.read)
        for item in known {
            if item.actor != TableLimits.wholeMac {
                try actor(item.actor, from: .knownNames)
            }
            switch item.kind {
            case .service: try string(item.string, .serviceKey, from: .knownNames)
            case .registrableDomain:
                try string(item.string, .name, .observedName, from: .knownNames)
                // A registrable domain is a public suffix and one label more.
                guard strings[Int(item.string)].bytes.contains(UInt8(ascii: ".")) else {
                    throw .referenceNotValid(.knownNames)
                }
            case .host: try string(item.string, .name, .observedName, from: .knownNames)
            }
        }
        try Self.ascending(.knownNames, known.map(\.order))
        return known
    }

    mutating func readKnownAddresses() throws(TableRefusal) -> [TableKnownAddress] {
        let known = try records(.knownAddresses, TableKnownAddress.read)
        for item in known where item.actor != TableLimits.wholeMac {
            try actor(item.actor, from: .knownAddresses)
        }
        try Self.ascending(.knownAddresses, known.map(\.order))
        return known
    }

    mutating func readScopes() throws(TableRefusal) -> [TableScope] {
        let scopes = try records(.scopes, TableScope.read)
        for scope in scopes {
            try actor(scope.owner, from: .scopes)
            let ownerKind = actors[Int(scope.owner)].kind
            guard scope.project == nil || ownerKind == .agent else { throw .scopeNotValid }
            if scope.fromRegistry {
                // A registry default: an agent's or bot's, for no project, with no identifier of its own, from a
                // preset a registry may name.
                let fromFile = [PresetKey.codingAgent, .modelOnly, .assistantBot].contains(scope.preset)
                guard ownerKind == .agent, scope.project == nil, scope.id == UUIDWords.zero, fromFile else {
                    throw .scopeNotValid
                }
            }
        }
        try Self.ascending(.scopes, scopes.map(\.order))
        let ids = scopes.filter { !$0.fromRegistry }.map(\.id)
        guard Set(ids).count == ids.count else { throw .repeatedIdentifier(.scopes) }
        return scopes
    }

    mutating func readRules() throws(TableRefusal) -> [TableRule] {
        let rules = try records(.rules, TableRule.read)
        for rule in rules {
            switch rule.subject {
            case let .session(root): try self.root(root, from: .rules)
            case let .agentInProject(agent, _): try actor(agent, .agent, from: .rules)
            case let .actor(index): try actor(index, from: .rules)
            case .everyone: break
            }
        }
        try Self.ascending(.rules, rules.map(\.order))
        guard Set(rules.map(\.id)).count == rules.count else { throw .repeatedIdentifier(.rules) }
        return rules
    }

    mutating func readGrants() throws(TableRefusal) -> [TableGrant] {
        let grants = try records(.grants, TableGrant.read)
        for grant in grants {
            switch grant.subject {
            case let .session(root): try self.root(root, from: .grants)
            case let .actor(index): try actor(index, from: .grants)
            }
            if case let .host(name) = grant.destination {
                try string(name, .name, .writtenName, from: .grants)
            }
        }
        try Self.ascending(.grants, grants.map(\.order))
        guard Set(grants.map(\.id)).count == grants.count else { throw .repeatedIdentifier(.grants) }
        return grants
    }

    mutating func readUsualUpload() throws(TableRefusal) -> [TableUsualUpload] {
        let usualUpload = try records(.usualUpload, TableUsualUpload.read)
        for item in usualUpload {
            try actor(item.actor, from: .usualUpload)
        }
        try Self.ascending(.usualUpload, usualUpload.map(\.order))
        return usualUpload
    }

    mutating func readPaused() throws(TableRefusal) -> [UInt32] {
        let paused = try records(.paused) { reader, offset throws(TableRefusal) in try reader.u32(offset) }
        for item in paused {
            try actor(item, from: .paused)
        }
        try Self.ascending(.paused, paused.map { TableOrder(first: UInt64($0)) })
        return paused
    }
}
