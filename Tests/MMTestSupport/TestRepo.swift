import Foundation
import MMGit

/// Gives each test its own temporary directory and a real git repo.
package final class TestRepo: Sendable {
    package let sandbox: URL
    package let url: URL

    package init(_ name: String = "repo") throws {
        let base = FileManager.default.temporaryDirectory.appending(path: "mm-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        // Temporary paths go through the /var symlink, but the code under test reports real paths.
        guard let resolved = realpath(base.path, nil) else { throw CocoaError(.fileNoSuchFile) }
        defer { free(resolved) }
        sandbox = URL(fileURLWithPath: String(cString: resolved), isDirectory: true)
        url = sandbox.appending(path: name, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try git("init", "-q", "-b", "main")
    }

    deinit { try? FileManager.default.removeItem(at: sandbox) }

    @discardableResult
    package func git(_ arguments: String..., in directory: URL? = nil, allowFailure: Bool = false) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["-c", "commit.gpgSign=false"] + arguments
        process.currentDirectoryURL = directory ?? url
        var environment = ProcessInfo.processInfo.environment
        environment["GIT_CONFIG_GLOBAL"] = "/dev/null"
        for role in ["AUTHOR", "COMMITTER"] {
            environment["GIT_\(role)_NAME"] = "test"
            environment["GIT_\(role)_EMAIL"] = "test@example.com"
        }
        process.environment = environment
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        if process.terminationStatus != 0, !allowFailure {
            throw CommandError.failed(status: process.terminationStatus, message: arguments.joined(separator: " "))
        }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines)
    }

    package func write(_ path: String, _ text: String, in directory: URL? = nil) throws {
        try write(path, Data(text.utf8), in: directory)
    }

    package func write(_ path: String, _ data: Data, in directory: URL? = nil) throws {
        let file = (directory ?? url).appending(path: path)
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file)
    }

    package func remove(_ path: String) throws {
        try FileManager.default.removeItem(at: url.appending(path: path))
    }

    package func link(_ path: String, to destination: String) throws {
        try FileManager.default.createSymbolicLink(
            atPath: url.appending(path: path).path, withDestinationPath: destination)
    }

    package func commit(_ message: String = "commit", in directory: URL? = nil) throws {
        try git("add", "-A", in: directory)
        try git("commit", "-q", "--allow-empty", "-m", message, in: directory)
    }

    /// Paths and contents of all files in `.git`, used to confirm that nothing was written.
    package func gitDirectoryContents() throws -> [String: Data] {
        let root = url.appending(path: ".git")
        var contents: [String: Data] = [:]
        for path in try FileManager.default.subpathsOfDirectory(atPath: root.path) {
            let file = root.appending(path: path)
            contents[path] = (try? Data(contentsOf: file)) ?? Data()
        }
        return contents
    }
}
