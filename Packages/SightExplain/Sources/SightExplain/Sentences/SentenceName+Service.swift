// SPDX-License-Identifier: Apache-2.0

public extension SentenceName {
    /// The name of a service the knowledge base recognizes, which its reader validated. It is never marked against the
    /// reserved names: it is the name the knowledge base gives that service, reviewed with the file.
    ///
    /// This takes the validated type, as `init(agent:)` takes the registry's, and never a `String`. Outside the
    /// package a `ServiceName` is made only from an entry the knowledge base's reader read
    /// (`ServiceName.init(service:)`), so no caller can pass text that no reader checked.
    init(service name: ServiceName) {
        self.init(validated: name.text)
    }

    /// The name of who runs a service, which the knowledge base's reader validated with it.
    init(owner: ServiceOwner) {
        self.init(validated: owner.text)
    }
}
