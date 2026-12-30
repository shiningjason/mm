import Foundation

/// Runs `git` so that it neither writes to the repo nor starts programs named in its config.
public struct GitRunner: Sendable {
    private static let safeConfig = [
        "-c", "core.fsmonitor=false",
        "-c", "core.hooksPath=/dev/null",
        "-c", "core.splitIndex=false",
        "-c", "diff.autoRefreshIndex=true",
        "-c", "diff.suppressBlankEmpty=false",
        "-c", "log.showSignature=false",
    ]
    private static let safeEnvironment = [
        "GIT_OPTIONAL_LOCKS": "0",
        "GIT_TERMINAL_PROMPT": "0",
        "GIT_LITERAL_PATHSPECS": "1",
        "GIT_NO_LAZY_FETCH": "1",
    ]

    private let runner: CommandRunner

    public init() {
        // /usr/bin/git looks up the real git on every call, which more than doubles the time it takes.
        let developer = ["/Library/Developer/CommandLineTools", "/Applications/Xcode.app/Contents/Developer"]
        let path = developer.map { $0 + "/usr/bin/git" }.first(where: FileManager.default.isExecutableFile(atPath:))
        runner = CommandRunner(executable: URL(fileURLWithPath: path ?? "/usr/bin/git"))
    }

    @discardableResult
    func run(
        _ arguments: [String], in directory: URL, environment: [String: String] = [:],
        input: Data? = nil, allowedStatuses: Set<Int32> = [0]
    ) async throws -> CommandRunner.Output {
        var arguments = arguments
        if arguments.first == "diff" { arguments.insert(contentsOf: ["--no-ext-diff", "--no-textconv"], at: 1) }
        precondition(
            arguments.first != "update-index" || environment["GIT_INDEX_FILE"] != nil,
            "update-index must work on a copy of the index")
        return try await runner.run(
            Self.safeConfig + arguments, in: directory,
            environment: Self.safeEnvironment.merging(environment) { $1 },
            input: input, allowedStatuses: allowedStatuses)
    }
}
