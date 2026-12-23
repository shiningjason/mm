import Testing

@testable import MMCore

@Suite struct SensitivePathTests {
    @Test(arguments: [
        ".env", "app/.env.local", ".ENV", "certs/server.pem", "a.key", "a.p12", "a.pfx",
        ".netrc", "home/id_rsa", "id_ed25519",
    ])
    func hides(_ path: String) {
        #expect(SensitivePath.matches(path))
    }

    @Test(arguments: [
        ".env.example", ".env.sample", ".env.template", "environment.swift", "id_rsa.pub",
        "keyboard.swift", ".env/readme.md",
    ])
    func shows(_ path: String) {
        #expect(!SensitivePath.matches(path))
    }
}
