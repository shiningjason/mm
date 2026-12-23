import Foundation
import Testing

@testable import MMGit

@Suite struct CommandRunnerTests {
    @Test(arguments: [("sleep 30", CommandError.timedOut), ("exec yes", CommandError.outputTooLarge)])
    func stopsRunawayProcess(_ script: String, _ expected: CommandError) async throws {
        let shell = CommandRunner(
            executable: URL(fileURLWithPath: "/bin/sh"), timeout: 1, maxOutput: 100_000)
        let start = Date()
        await #expect(throws: expected) {
            try await shell.run(["-c", script], in: FileManager.default.temporaryDirectory)
        }
        #expect(Date().timeIntervalSince(start) < 10)
    }
}
