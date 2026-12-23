import Foundation
import MMCore
import MMTestSupport
import Testing

@testable import MMGit

@Suite struct WorktreeFilesTests {
    private let files = WorktreeFiles(git: GitRunner())

    @Test func listsOneLevel() async throws {
        let repo = try TestRepo()
        try repo.write(".gitignore", "build/\n")
        try repo.write("b.txt", "b\n")
        try repo.write("deleted.txt", "x\n")
        try repo.write("src/main.swift", "x\n")
        try repo.write("src/deep/a.swift", "x\n")
        try repo.commit()
        try repo.write("build/out", "x\n")
        try repo.write("new.txt", "x\n")
        try repo.remove("deleted.txt")
        try repo.link("link", to: "b.txt")

        let root = try await files.entries(in: "", of: repo.url)
        #expect(root.map(\.name) == ["src", ".gitignore", "b.txt", "link", "new.txt"])
        #expect(root.map(\.kind) == [.directory, .file, .file, .symlink, .file])
        let src = try await files.entries(in: "src", of: repo.url)
        #expect(src.map(\.path) == ["src/deep", "src/main.swift"])
    }

    @Test func readsContentByKind() async throws {
        let repo = try TestRepo()
        try repo.write("a.txt", "你好\n")
        try repo.write("bin", Data([1, 0, 2]))
        try repo.write("big.txt", Data(repeating: 65, count: WorktreeFiles.maxFileSize + 1))
        try repo.write(".env", "SECRET=1\n")
        try repo.write("inner/b.txt", "b\n")
        try repo.link("inside", to: "inner/b.txt")
        try repo.link("config.txt", to: ".env")

        #expect(try await files.content(of: "a.txt", in: repo.url).text == "你好\n")
        #expect(try await files.content(of: "inside", in: repo.url).text == "b\n")
        #expect(try await files.content(of: "bin", in: repo.url).kind == .binary)
        #expect(try await files.content(of: "big.txt", in: repo.url).kind == .tooLarge)
        for path in [".env", "config.txt"] {
            let content = try await files.content(of: path, in: repo.url)
            #expect(content.kind == .sensitive)
            #expect(content.text == nil)
        }
    }

    @Test(arguments: [
        "", "/etc/hosts", "../outside.txt", "src/../../outside.txt", "./a.txt", "a.txt/",
        ".git/config", ".GIT/config", "ignored.log", "to-ignored", "to-outside", "to-git",
        "outside-dir/outside.txt", "missing", "src", "*.txt", "a.txt\0",
    ])
    func rejectsUnsafePaths(_ path: String) async throws {
        let repo = try TestRepo()
        try repo.write("outside.txt", "secret\n", in: repo.sandbox)
        try repo.write(".gitignore", "*.log\n")
        try repo.write("a.txt", "a\n")
        try repo.write("src/b.txt", "b\n")
        try repo.write("ignored.log", "x\n")
        try repo.link("to-ignored", to: "ignored.log")
        try repo.link("to-outside", to: "../outside.txt")
        try repo.link("to-git", to: ".git/config")
        try repo.link("outside-dir", to: "..")
        await #expect(throws: FileAccessError.notFound) {
            try await files.content(of: path, in: repo.url)
        }
    }

    @Test(arguments: ["..", ".git", "/", "missing", "link", "src/.."])
    func rejectsUnsafeDirectories(_ path: String) async throws {
        let repo = try TestRepo()
        try repo.write("src/a.txt", "a\n")
        try repo.link("link", to: "..")
        await #expect(throws: FileAccessError.notFound) {
            try await files.entries(in: path, of: repo.url)
        }
    }
}
