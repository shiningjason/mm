import Foundation
import MMGit

/// Asks the `tailscale` command how it is set up.
public struct TailscaleReader: Sendable {
    public init() {}

    public func status(port: Int) async -> TailscaleStatus {
        let paths = [
            "/usr/local/bin/tailscale", "/opt/homebrew/bin/tailscale",
            "/Applications/Tailscale.app/Contents/MacOS/Tailscale",
        ]
        guard let path = paths.first(where: FileManager.default.isExecutableFile(atPath:)) else {
            return .notInstalled
        }
        let tailscale = CommandRunner(executable: URL(fileURLWithPath: path), timeout: 5)
        let directory = FileManager.default.temporaryDirectory
        // Any failure here means the same to the user: Tailscale has to be started first.
        guard let node = try? await tailscale.run(["status", "--json"], in: directory, allowedStatuses: [0, 1]),
            let serve = try? await tailscale.run(["serve", "status", "--json"], in: directory)
        else { return .notRunning }
        return TailscaleStatusParser.parse(node: node.stdout, serve: serve.stdout, port: port)
    }
}
