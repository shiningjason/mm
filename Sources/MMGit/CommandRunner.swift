import Foundation

public enum CommandError: Error, Equatable {
    case launchFailed(String)
    case failed(status: Int32, message: String)
    case timedOut
    case outputTooLarge
    case unexpectedOutput(String)
}

public struct CommandOutput: Sendable {
    public var status: Int32
    public var stdout: Data

    public var text: String {
        String(decoding: stdout, as: UTF8.self).trimmingCharacters(in: .newlines)
    }

    /// Splits NUL-separated output.
    public var records: [String] {
        stdout.split(separator: 0).map { String(decoding: $0, as: UTF8.self) }
    }
}

/// Runs a program without a shell and with a minimal environment, a timeout and an output limit.
public final class CommandRunner: Sendable {
    private let executable: URL
    private let timeout: TimeInterval
    private let maxOutput: Int
    private let queue: OperationQueue

    public init(
        executable: URL,
        timeout: TimeInterval = 20,
        maxOutput: Int = 64 * 1024 * 1024
    ) {
        self.executable = executable
        self.timeout = timeout
        self.maxOutput = maxOutput
        queue = OperationQueue()
        queue.maxConcurrentOperationCount = 6
        queue.qualityOfService = .userInitiated
    }

    @discardableResult
    public func run(
        _ arguments: [String],
        in directory: URL,
        environment: [String: String] = [:],
        input: Data? = nil,
        allowedStatuses: Set<Int32> = [0]
    ) async throws -> CommandOutput {
        try await withCheckedThrowingContinuation { continuation in
            queue.addOperation {
                continuation.resume(
                    with: Result {
                        try self.runBlocking(
                            arguments, in: directory, environment: environment,
                            input: input, allowedStatuses: allowedStatuses)
                    })
            }
        }
    }

    private func runBlocking(
        _ arguments: [String], in directory: URL, environment: [String: String],
        input: Data?, allowedStatuses: Set<Int32>
    ) throws -> CommandOutput {
        let scratch = try TemporaryDirectory()
        defer { scratch.remove() }

        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = directory

        let inherited = ProcessInfo.processInfo.environment
        var env = [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin",
            "HOME": NSHomeDirectory(),
            "LC_ALL": "C",
        ]
        for key in ["DEVELOPER_DIR", "TMPDIR"] { env[key] = inherited[key] }
        process.environment = env.merging(environment) { $1 }

        // Use files for stdin and stderr to avoid SIGPIPE and pipe deadlocks.
        if let input {
            let url = scratch.url.appending(path: "stdin")
            try input.write(to: url)
            process.standardInput = try FileHandle(forReadingFrom: url)
        } else {
            process.standardInput = FileHandle.nullDevice
        }
        let errorURL = scratch.url.appending(path: "stderr")
        try Data().write(to: errorURL)
        process.standardError = try FileHandle(forWritingTo: errorURL)
        let pipe = Pipe()
        process.standardOutput = pipe

        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        do {
            try process.run()
        } catch {
            throw CommandError.launchFailed(error.localizedDescription)
        }
        try? pipe.fileHandleForWriting.close()

        let deadline = Date().addingTimeInterval(timeout)
        do {
            let stdout = try readAll(pipe.fileHandleForReading.fileDescriptor, until: deadline)
            guard exited.wait(timeout: .now() + max(0, deadline.timeIntervalSinceNow)) == .success
            else { throw CommandError.timedOut }

            let status = process.terminationStatus
            guard process.terminationReason == .exit, allowedStatuses.contains(status) else {
                let message = (try? String(contentsOf: errorURL, encoding: .utf8)) ?? ""
                throw CommandError.failed(
                    status: status, message: message.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            return CommandOutput(status: status, stdout: stdout)
        } catch {
            if process.isRunning {
                kill(process.processIdentifier, SIGKILL)
                exited.wait()
            }
            throw error
        }
    }

    private func readAll(_ descriptor: Int32, until deadline: Date) throws -> Data {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let remaining = deadline.timeIntervalSinceNow
            guard remaining > 0 else { throw CommandError.timedOut }
            var item = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            let ready = poll(&item, 1, Int32(min(remaining * 1000 + 1, 60_000)))
            if ready == 0 || (ready < 0 && errno == EINTR) { continue }
            guard ready > 0 else { throw CommandError.unexpectedOutput("poll: \(errno)") }
            let count = read(descriptor, &buffer, buffer.count)
            if count == 0 { return data }
            if count < 0 {
                if errno == EINTR { continue }
                throw CommandError.unexpectedOutput("read: \(errno)")
            }
            data.append(contentsOf: buffer[0..<count])
            guard data.count <= maxOutput else { throw CommandError.outputTooLarge }
        }
    }
}

struct TemporaryDirectory {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appending(path: "mm-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: url, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
    }

    func remove() {
        try? FileManager.default.removeItem(at: url)
    }
}
