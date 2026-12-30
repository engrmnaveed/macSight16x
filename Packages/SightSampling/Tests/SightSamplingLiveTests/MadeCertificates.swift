// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Certificates that a test makes up in a temporary folder of its own, with keys that nobody trusts and that go with
/// the folder. The tool is `/usr/bin/openssl`, which every Mac has. It asks no keychain and no server.
struct MadeCertificates {
    struct Refused: Error {}

    static let tool = "/usr/bin/openssl"

    /// What a certificate says of itself that is meant for signing code.
    static let forCode = "basicConstraints=critical,CA:false\nkeyUsage=critical,digitalSignature\n"
        + "extendedKeyUsage=critical,codeSigning"
    /// What one says that is meant for issuing others.
    static let forIssuing = "basicConstraints=critical,CA:true\nkeyUsage=critical,keyCertSign"

    let folder: URL

    init() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "sight-made-certificates-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    }

    func remove() {
        try? FileManager.default.removeItem(at: folder)
    }

    /// Makes a certificate that says `extensions` of itself, issued by an earlier one or by itself.
    func make(_ name: String, _ extensions: String, by issuer: String? = nil) throws {
        let settings = "[req]\ndistinguished_name=name\nprompt=no\n[name]\nCN=Made Up \(name)\n[all]\n\(extensions)\n"
        try Data(settings.utf8).write(to: folder.appending(path: name + ".cnf"))
        let (settingsFile, key, request) = (path(name + ".cnf"), path(name + ".key"), path(name + ".csr"))
        try run(["ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", key])
        try run(["req", "-new", "-config", settingsFile, "-key", key, "-out", request])
        let signer = issuer.map { ["-CA", path($0 + ".pem"), "-CAkey", path($0 + ".key")] } ?? ["-signkey", key]
        try run(["x509", "-req", "-sha256", "-days", "3650", "-set_serial", "7", "-in", request] + signer
            + ["-extfile", settingsFile, "-extensions", "all", "-out", path(name + ".pem")])
    }

    /// The certificate part of a signature over some bytes, signed by one certificate and with others beside it.
    func sign(_ bytes: Data, by name: String, beside others: [String] = []) throws -> Data {
        try bytes.write(to: folder.appending(path: "bytes"))
        let beside = try others.map { try Data(contentsOf: folder.appending(path: $0 + ".pem")) }.reduce(Data(), +)
        try beside.write(to: folder.appending(path: "beside.pem"))
        try run(["cms", "-sign", "-binary", "-md", "sha256", "-in", path("bytes"), "-outform", "DER"]
            + ["-signer", path(name + ".pem"), "-inkey", path(name + ".key"), "-out", path("part")]
            + (others.isEmpty ? [] : ["-certfile", path("beside.pem")]))
        return try Data(contentsOf: folder.appending(path: "part"))
    }

    private func path(_ file: String) -> String {
        folder.appending(path: file).path
    }

    private func run(_ arguments: [String]) throws {
        guard try ChildProcess(Self.tool, arguments).exitStatus() == 0 else { throw Refused() }
    }
}
