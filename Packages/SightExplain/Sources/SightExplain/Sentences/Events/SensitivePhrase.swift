// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What a sensitive read read, in a sentence's words: one phrase for each kind of thing (`SensitiveThing`), never a
/// file's name, a path or a value (hard rule 5; `WordsKey` says how they are looked up).
///
/// "your AWS credentials file" is the copy guide's (§3, Sensitive read); the others are proposals, after the access
/// ledger's keys (§8).
enum SensitivePhrase: WordsKey {
    /// "your SSH key". Proposal.
    case sshKey
    /// "your AWS credentials file" (copy guide §3).
    case awsCredentials
    /// "your Google Cloud login". Proposal.
    case googleCloudLogin
    /// "your GitHub CLI login". Proposal.
    case gitHubCLILogin
    /// "your npm token". Proposal.
    case npmToken
    /// "your Docker login". Proposal.
    case dockerLogin
    /// "a .env file". Proposal: a project can hold several, so none is "your" one.
    case environmentFile
    /// "your Kubernetes config". Proposal.
    case kubernetesConfig

    /// The phrase for a kind of thing.
    init(_ thing: SensitiveThing) {
        self = switch thing {
        case .sshKey: .sshKey
        case .awsCredentials: .awsCredentials
        case .googleCloudLogin: .googleCloudLogin
        case .gitHubCLILogin: .gitHubCLILogin
        case .npmToken: .npmToken
        case .dockerLogin: .dockerLogin
        case .environmentFile: .environmentFile
        case .kubernetesConfig: .kubernetesConfig
        }
    }

    func resource(_: String, _: String, _: String, _: String) -> LocalizedStringResource {
        let comment: StaticString = "What an agent read, after 'read' in a sentence. Never a file's name or a path."
        return switch self {
        case .sshKey: LocalizedStringResource("your SSH key", comment: comment)
        case .awsCredentials: LocalizedStringResource("your AWS credentials file", comment: comment)
        case .googleCloudLogin: LocalizedStringResource("your Google Cloud login", comment: comment)
        case .gitHubCLILogin: LocalizedStringResource("your GitHub CLI login", comment: comment)
        case .npmToken: LocalizedStringResource("your npm token", comment: comment)
        case .dockerLogin: LocalizedStringResource("your Docker login", comment: comment)
        case .environmentFile: LocalizedStringResource("a .env file", comment: comment)
        case .kubernetesConfig: LocalizedStringResource("your Kubernetes config", comment: comment)
        }
    }
}
