import Foundation

public struct DiffBase: Sendable, Equatable {
    /// Branch name for display, such as origin/main. Nil when the base is HEAD or an empty tree.
    public var name: String?
    /// A commit or tree that can be passed to `git diff`.
    public var object: String
}

struct BaseResolver {
    let git: GitRunner
    let worktree: URL

    func resolve(mainBranch: String?) async throws -> DiffBase {
        guard let head = try await headCommit() else {
            let emptyTree = try await git.run(
                ["hash-object", "-t", "tree", "--stdin"], in: worktree, input: Data())
            return DiffBase(name: nil, object: emptyTree.text)
        }
        let current = try await currentBranch()

        var best: (distance: Int, base: DiffBase)?
        var seen: Set<String> = []
        var branches = try await candidates(mainBranch: mainBranch)
        // The branch may have been deleted since the user chose it.
        if branches.isEmpty, mainBranch != nil { branches = try await candidates(mainBranch: nil) }
        for (ref, commit) in branches
        where ref != current && seen.insert(commit).inserted {
            let mergeBase = try await git.run(
                ["merge-base", commit, "HEAD"], in: worktree, allowedStatuses: [0, 1])
            guard mergeBase.status == 0 else { continue }
            let count = try await git.run(
                ["rev-list", "--count", "\(mergeBase.text)..HEAD"], in: worktree)
            guard let distance = Int(count.text) else {
                throw CommandError.unexpectedOutput("rev-list --count")
            }
            if let best, best.distance <= distance { continue }
            best = (distance, DiffBase(name: Self.displayName(ref), object: mergeBase.text))
        }
        return best?.base ?? DiffBase(name: nil, object: head)
    }

    /// Existing candidate branches and their commits, in order of preference.
    private func candidates(mainBranch: String?) async throws -> [(ref: String, commit: String)] {
        let originHead = "refs/remotes/origin/HEAD"
        let names = mainBranch.map { [$0] } ?? ["main", "master"]
        // The app shows remote branches as origin/main, so accept a name with its remote too.
        let remote = names.flatMap { ["refs/remotes/origin/\($0)", "refs/remotes/\($0)"] }
        let local = names.map { "refs/heads/\($0)" }
        let output = try await git.run(
            ["for-each-ref", "--format=%(refname) %(objectname) %(symref)", originHead] + remote + local,
            in: worktree)
        var refs: [String: (ref: String, commit: String)] = [:]
        for line in output.text.split(separator: "\n") {
            let fields = line.split(separator: " ").map(String.init)
            guard fields.count >= 2 else { continue }
            refs[fields[0]] = (fields.count > 2 ? fields[2] : fields[0], fields[1])
        }
        // Repos set up with a manual `git remote add` usually have no origin/HEAD.
        let preferred = mainBranch == nil && refs[originHead] != nil ? [originHead] : remote
        return (preferred + local).compactMap { refs[$0] }
    }

    /// Nil in a repo without commits.
    private func headCommit() async throws -> String? {
        let output = try await git.run(
            ["rev-parse", "--verify", "--quiet", "HEAD^{commit}"],
            in: worktree, allowedStatuses: [0, 1])
        return output.status == 0 ? output.text : nil
    }

    /// Nil when HEAD is detached.
    private func currentBranch() async throws -> String? {
        let output = try await git.run(
            ["symbolic-ref", "--quiet", "HEAD"], in: worktree, allowedStatuses: [0, 1])
        return output.status == 0 ? output.text : nil
    }

    private static func displayName(_ ref: String) -> String {
        for prefix in ["refs/remotes/", "refs/heads/"] where ref.hasPrefix(prefix) {
            return String(ref.dropFirst(prefix.count))
        }
        return ref
    }
}
