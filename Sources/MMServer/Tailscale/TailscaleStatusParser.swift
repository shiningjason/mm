import Foundation

/// Reads the output of `tailscale status` and `tailscale serve status`.
enum TailscaleStatusParser {
    private struct Node: Decodable {
        let backendState: String

        enum CodingKeys: String, CodingKey {
            case backendState = "BackendState"
        }
    }

    private struct Serve: Decodable {
        struct Site: Decodable {
            struct Handler: Decodable {
                let proxy: String?

                enum CodingKeys: String, CodingKey {
                    case proxy = "Proxy"
                }
            }
            let handlers: [String: Handler]?

            enum CodingKeys: String, CodingKey {
                case handlers = "Handlers"
            }
        }
        struct Port: Decodable {
            let forward: String?

            enum CodingKeys: String, CodingKey {
                case forward = "TCPForward"
            }
        }
        /// Keyed by port number.
        let tcp: [String: Port]?
        let web: [String: Site]?
        let allowFunnel: [String: Bool]?
        /// Set while `tailscale serve` or `tailscale funnel` runs without `--bg`, keyed by session.
        let foreground: [String: Serve]?

        enum CodingKeys: String, CodingKey {
            case tcp = "TCP"
            case web = "Web"
            case allowFunnel = "AllowFunnel"
            case foreground = "Foreground"
        }
    }

    static func parse(node: Data, serve: Data, port: Int) -> TailscaleStatus {
        // Output that cannot be read counts as not set up, which blocks pairing.
        guard let node = try? JSONDecoder().decode(Node.self, from: node), node.backendState == "Running" else {
            return .notRunning
        }
        func isServer(_ target: String?) -> Bool {
            guard let target, let url = URLComponents(string: target) else { return false }
            return url.port == port && ["127.0.0.1", "localhost"].contains(url.host)
        }
        guard let serve = try? JSONDecoder().decode(Serve.self, from: serve) else { return .notServing }
        var hosts: [String] = []
        for config in [serve] + (serve.foreground ?? [:]).values {
            let publicHosts = (config.allowFunnel ?? [:]).filter(\.value).keys
            for (port, entry) in config.tcp ?? [:] where isServer(entry.forward.map { "tcp://\($0)" }) {
                if publicHosts.contains(where: { $0.hasSuffix(":\(port)") }) { return .publicFunnel }
            }
            for (host, site) in config.web ?? [:] {
                let handlers = (site.handlers ?? [:]).filter { isServer($0.value.proxy) }
                if !handlers.isEmpty, publicHosts.contains(host) { return .publicFunnel }
                // The phone needs the server itself at the root, over plain HTTP.
                if let root = handlers["/"]?.proxy.flatMap(URLComponents.init(string:)),
                    root.scheme == "http", ["", "/"].contains(root.path)
                {
                    hosts.append(host)
                }
            }
        }
        guard let host = hosts.min() else { return .notServing }
        let address = host.hasSuffix(":443") ? String(host.dropLast(4)) : host
        guard let url = URL(string: "https://\(address)") else { return .notServing }
        return .ready(url)
    }
}
