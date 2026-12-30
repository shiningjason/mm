import Foundation

/// Runs a program without a shell and with a minimal environment, a timeout and an output limit.
public final class CommandRunner: Sendable {
    public struct Output: Sendable {
        public let status: Int32
        public let stdout: Data

        public var text: String {
            String(decoding: stdout, as: UTF8.self).trimmingCharacters(in: .newlines)
        }

        /// Splits NUL-separated output.
        public var records: [String] {
            stdout.split(separator: 0).map { String(decoding: $0, as: UTF8.self) }
        }
    }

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
    ) async throws -> Output {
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
    ) throws -> Output {
        let scratch = try TemporaryDirectory()
        defer { scratch.remove() }

        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = directory
        process.environment = Self.baseEnvironment.merging(environment) { $1 }
        // Use files for stdin and stderr to avoid SIGPIPE and pipe deadlocks.
        process.standardInput = try inputHandle(for: input, in: scratch)
        let errorURL = scratch.url.appending(path: "stderr")
        try Data().write(to: errorURL)
        process.standardError = try FileHandle(forWritingTo: errorURL)

        let output = try waitForOutput(of: process)
        let status = process.terminationStatus
        guard process.terminationReason == .exit, allowedStatuses.contains(status) else {
            // The message only helps with debugging, so the status is enough without it.
            let message = (try? String(contentsOf: errorURL, encoding: .utf8)) ?? ""
            throw CommandError.failed(
                status: status, message: message.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return Output(status: status, stdout: output)
    }

    private static var baseEnvironment: [String: String] {
        let inherited = ProcessInfo.processInfo.environment
        var environment = [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin",
            "HOME": NSHomeDirectory(),
            "LC_ALL": "C",
        ]
        for key in ["DEVELOPER_DIR", "TMPDIR"] { environment[key] = inherited[key] }
        return environment
    }

    private func inputHandle(for input: Data?, in scratch: TemporaryDirectory) throws -> FileHandle {
        guard let input else { return .nullDevice }
        let file = scratch.url.appending(path: "stdin")
        try input.write(to: file)
        return try FileHandle(forReadingFrom: file)
    }

    /// Starts the process and returns what it printed. Kills it if anything goes wrong before it exits.
    private func waitForOutput(of process: Process) throws -> Data {
        let pipe = Pipe()
        process.standardOutput = pipe
        // Waiting is safe here, because this runs on the runner's own queue and not in an async function.
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        do {
            try process.run()
        } catch {
            throw CommandError.launchFailed(error.localizedDescription)
        }
        // If this fails, reading runs into the timeout instead of seeing the end of the output.
        try? pipe.fileHandleForWriting.close()

        let deadline = Date().addingTimeInterval(timeout)
        do {
            let output = try readAll(pipe.fileHandleForReading.fileDescriptor, until: deadline)
            guard exited.wait(timeout: .now() + max(0, deadline.timeIntervalSinceNow)) == .success
            else { throw CommandError.timedOut }
            return output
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
