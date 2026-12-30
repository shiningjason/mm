import Foundation
import Testing

@testable import MMServer

/// Publishing the server by mistake must be noticed, so this uses output in Tailscale's own format.
@Test func tailscaleStatusNoticesPublicFunnel() throws {
    func status(funnel: Bool = false, tcpFunnel: Bool = false, port: Int = 48710, state: String = "Running")
        -> TailscaleStatus
    {
        let serve = """
            {"TCP": {"443": {"HTTPS": true}, "10000": {"TCPForward": "127.0.0.1:48710"}},
             "AllowFunnel": {"mac.tail0.ts.net:10000": \(tcpFunnel)},
             "Web": {"mac.tail0.ts.net:443": {"Handlers": {"/": {"Proxy": "http://127.0.0.1:48710"}}},
                     "broken.tail0.ts.net:443": {"Handlers": {"/": {"Proxy": "http://127.0.0.1:48710/path"}}}},
             "Foreground": {"session": {
               "Web": {"mac.tail0.ts.net:8443": {"Handlers": {"/": {"Proxy": "http://localhost:48710/"}}}},
               "AllowFunnel": {"mac.tail0.ts.net:8443": \(funnel)}}}}
            """
        let node = #"{"BackendState": "\#(state)", "Self": {"DNSName": "mac.tail0.ts.net."}}"#
        return TailscaleStatusParser.parse(node: Data(node.utf8), serve: Data(serve.utf8), port: port)
    }
    let address = try #require(URL(string: "https://mac.tail0.ts.net"))
    #expect(status() == .ready(address))
    #expect(status(funnel: true) == .publicFunnel)
    #expect(status(tcpFunnel: true) == .publicFunnel)
    #expect(status(port: 1) == .notServing)
    #expect(status(state: "Stopped") == .notRunning)
}
