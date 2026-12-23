import Foundation
import Testing

@testable import MMCore

/// A scanned QR code must never make the phone send its pairing code outside the tailnet.
@Test(arguments: [
    "mm://pair?server=http://mac.tail.ts.net&code=1", "mm://pair?server=https://example.com&code=1",
    "mm://pair?server=https://mac.ts.net.evil.com&code=1", "mm://pair?server=https://evilts.net&code=1",
    "mm://pair?server=https://user@mac.tail.ts.net&code=1", "https://pair?server=https://mac.tail.ts.net&code=1",
    "mm://pair?server=https://mac.tail.ts.net",
])
func pairingLinkRejectsUntrustedServers(_ link: String) throws {
    #expect(PairingLink(url: try #require(URL(string: link))) == nil)
}
