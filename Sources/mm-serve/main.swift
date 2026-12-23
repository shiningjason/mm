import Foundation
import Hummingbird
import MMCore
import MMServer

// Development tool that runs the server without the Mac app.
setlinebuf(stdout)  // Shows the pairing link at once when the output is piped.
let arguments = Array(CommandLine.arguments.dropFirst())
let port = 8787
guard arguments.count >= 2, let address = URL(string: arguments[0]) else {
    print("Usage: mm-serve <https://mac.tailnet.ts.net> <directory>...")
    exit(2)
}

let state = URL.applicationSupportDirectory.appending(path: "mm-dev")
let identity = try MacIdentity.load(from: state)
let codes = PairingCodes()
let library = WorktreeLibrary(
    fingerprintKey: identity.fingerprintKey,
    configuration: LibraryConfiguration(roots: arguments.dropFirst().map { URL(fileURLWithPath: $0) }))
let server = APIServer(
    identity: identity, macName: Host.current().localizedName ?? "Mac",
    devices: try DeviceStore(directory: state), codes: codes, library: library)

guard let link = PairingLink(server: address, code: await codes.issue())?.url else {
    print("The address must be an https://*.ts.net URL.")
    exit(2)
}
print("Expose the server to your tailnet: \(TailscaleStatus.serveCommand(port: port))")
print("Pairing link, valid for \(Int(PairingCodes.lifetime)) seconds: \(link.absoluteString)")
try await server.makeApplication(port: port).runService()
