// SPDX-License-Identifier: Apache-2.0

/// What an agent read that a person keeps secret: the keys of the copy guide's access ledger (§8).
///
/// The list is fixed, so a sentence names a thing in its own words and never with a file's name: nothing that was read,
/// no path and no value, is carried (hard rule 5).
public enum SensitiveThing: Sendable, Hashable, CaseIterable {
    /// An SSH key.
    case sshKey
    /// AWS credentials: "your AWS credentials file".
    case awsCredentials
    /// A Google Cloud login.
    case googleCloudLogin
    /// A GitHub CLI login.
    case gitHubCLILogin
    /// An npm token.
    case npmToken
    /// A Docker login.
    case dockerLogin
    /// An `.env` file.
    case environmentFile
    /// A Kubernetes config.
    case kubernetesConfig
}
