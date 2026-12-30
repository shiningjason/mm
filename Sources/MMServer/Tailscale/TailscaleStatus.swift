import Foundation

/// How this Mac's Tailscale is set up for the server.
public enum TailscaleStatus: Sendable, Equatable {
    case notInstalled
    case notRunning
    /// Tailscale runs, but no HTTPS address points to the server yet.
    case notServing
    /// The server's address is open to the public internet.
    case publicFunnel
    case ready(URL)

    public static func serveCommand(port: Int) -> String { "tailscale serve --bg \(port)" }
}
