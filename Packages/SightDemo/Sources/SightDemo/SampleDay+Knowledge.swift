// SPDX-License-Identifier: Apache-2.0

extension SampleDay {
    /// The demo's destination knowledge base: a schema 1 file (destinations.md §6.1), which `DemoActivity` reads
    /// through the real reader, so every rule of a shipped file holds for it. It lists the seven services the copy
    /// guide names (§8), on the hosts the sample connections reach, and the sixteen it counts but does not name
    /// ("Sample service 1" to "Sample service 16", on `sample-1.example` to `sample-16.example`), which it places in
    /// content delivery, since the file's list of categories has no neutral one (destinations.md §6.3).
    ///
    /// Each domain is a host the sample day reaches, as the guide gives it, and not a wider domain, so the demo claims
    /// no more than its day needs. GitHub's `github.com` also covers `api.github.com`: the reader refuses a domain
    /// under another of the same service.
    ///
    /// It is sample data, not the shipped file (M2-09). Each source is a page under a name reserved for examples, which
    /// the reader checks for form only and never opens. Three of the guide's destinations are not in it, because no
    /// file may state them: Acme staging, the person's own service (M2-22); Postgres on this Mac, which is read from
    /// the address alone; and `files.drop.example`, which no service lists.
    static var knowledgeBaseFile: [UInt8] {
        let samples = (1 ... sampleServiceCount).map { number in
            // Only the number is written into the text: every other byte is fixed here.
            """
            {"key":"sample-service-\(number)","name":"Sample service \(number)","owner":"Sample owner",\
            "category":"content-delivery","description":"A sample service the copy guide counts but does not name.",\
            "domains":["sample-\(number).example"],"sharedDomains":[],"sources":["https://sources.example/demo"]}
            """
        }
        let text = """
        {"schema":1,"kind":"destinations","sequence":1,"updated":"2026-12-02","services":[\
        {"key":"anthropic","name":"Anthropic","owner":"Anthropic","category":"model-providers",\
        "description":"Runs AI models and the API that answers prompts.",\
        "domains":["api.anthropic.com"],"sharedDomains":[],"sources":["https://sources.example/demo"]},\
        {"key":"github","name":"GitHub","owner":"GitHub","category":"code-hosting",\
        "description":"Hosts source code and the files that go with it.",\
        "domains":["github.com","objects.githubusercontent.com"],"sharedDomains":[],\
        "sources":["https://sources.example/demo"]},\
        {"key":"npm","name":"npm","owner":"GitHub","category":"package-registries",\
        "description":"The registry JavaScript packages are installed from.",\
        "domains":["registry.npmjs.org"],"sharedDomains":[],"sources":["https://sources.example/demo"]},\
        {"key":"pypi","name":"PyPI","owner":"Python Software Foundation","category":"package-registries",\
        "description":"The registry Python packages are installed from.",\
        "domains":["pypi.org","files.pythonhosted.org"],"sharedDomains":[],"sources":["https://sources.example/demo"]},\
        {"key":"toolchain-telemetry","name":"Toolchain telemetry","owner":"Example Toolchain","category":"analytics",\
        "description":"Usage reports from an example toolchain.",\
        "domains":["telemetry.toolchain.example"],"sharedDomains":[],"sources":["https://sources.example/demo"]},\
        {"key":"gmail","name":"Gmail","owner":"Google","category":"messaging",\
        "description":"Email, read and sent through an app or the web.",\
        "domains":["imap.gmail.com"],"sharedDomains":[],"sources":["https://sources.example/demo"]},\
        {"key":"telegram","name":"Telegram","owner":"Telegram","category":"messaging",\
        "description":"Messages sent and read through its apps and bots.",\
        "domains":["api.telegram.org"],"sharedDomains":[],"sources":["https://sources.example/demo"]},\
        \(samples.joined(separator: ","))]}
        """
        return Array(text.utf8)
    }
}
