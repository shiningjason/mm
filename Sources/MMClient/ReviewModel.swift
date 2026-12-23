import Foundation
import MMCore
import Observation

/// The state of one worktree's review screen: loaded diffs and what is expanded.
@MainActor @Observable
public final class ReviewModel {
    public enum DirectoryState: Sendable, Equatable {
        case none, partial, all
    }

    /// Diffs with more changed lines than this stay collapsed until opened.
    private static let largeDiffLines = 2000

    private let itemID: String
    private let phone: PhoneModel
    private var diffs: [String: (file: FileChange, rows: [ChangeRow])] = [:]
    private var errors: [String: ClientError] = [:]
    /// Choices made by the user or by reviewing. Anything else uses the default.
    private var fileExpansion: [String: Bool] = [:]
    private var collapsedDirectories: Set<String> = []
    @ObservationIgnored private var cachedTree: (files: [FileChange], tree: ChangeTree)?

    public init(phone: PhoneModel, itemID: String) {
        self.phone = phone
        self.itemID = itemID
    }

    public var item: WorktreeItem? { phone.item(itemID) }
    public var files: [FileChange] { item?.changes?.files ?? [] }

    public var tree: ChangeTree {
        let files = files
        if let cachedTree, cachedTree.files == files { return cachedTree.tree }
        let tree = ChangeTree(files)
        cachedTree = (files, tree)
        return tree
    }

    public var rows: [ChangeRow] {
        var rows: [ChangeRow] = []
        func add(_ directory: ChangeTree, depth: Int) {
            for child in directory.directories {
                rows.append(ChangeRow("d:\(child.path)", .directory(child, depth: depth)))
                if isExpanded(child) { add(child, depth: depth + 1) }
            }
            for file in directory.files {
                rows.append(ChangeRow("f:\(file.path)", .file(file, depth: depth)))
                if isExpanded(file) { rows += body(of: file) }
            }
        }
        add(tree, depth: 0)
        return rows
    }

    private func body(of file: FileChange) -> [ChangeRow] {
        if file.kind != .text { return [ChangeRow("n:\(file.path)", .hidden(file.kind))] }
        if let error = errors[file.path] { return [ChangeRow("n:\(file.path)", .failed(file, error))] }
        // A diff of another version must not be shown, since checking the file marks the listed one.
        if let diff = diffs[file.path], diff.file == file { return diff.rows }
        return [ChangeRow("l:\(file.path)", .loading(file))]
    }

    public func refresh() async {
        guard let item else { return }
        let before = Dictionary(files.map { ($0.path, state(of: $0)) }) { first, _ in first }
        await phone.refresh(item)
        errors = [:]
        expandFilesChanged(since: before)
    }

    // MARK: - Diffs

    /// Shows the file as loading, which makes its row load it again.
    public func retry(_ file: FileChange) { errors[file.path] = nil }

    public func loadDiff(of file: FileChange) async {
        guard let item else { return }
        do {
            let before = [file.path: state(of: file)]
            let diff = try await phone.diff(of: file, in: item)
            diffs[file.path] = (diff.change, await Self.rows(for: diff))
            expandFilesChanged(since: before)
        } catch let error as ClientError {
            errors[file.path] = error
        } catch {
            // Cancelled because the row scrolled away. It loads again when it comes back.
        }
    }

    nonisolated private static func rows(for diff: FileDiff) async -> [ChangeRow] {
        ChangeRow.rows(for: diff)
    }

    // MARK: - Review

    public func state(of file: FileChange) -> ReviewState {
        phone.ledger.state(of: file, in: itemID)
    }

    public func state(of directory: ChangeTree) -> DirectoryState {
        let files = directory.allFiles
        let reviewed = files.count { state(of: $0) == .reviewed }
        return reviewed == 0 ? .none : reviewed == files.count ? .all : .partial
    }

    /// Pass the file as shown, so that a version the user has not seen is never marked.
    public func toggle(_ file: FileChange) {
        setReviewed(state(of: file) != .reviewed, [file])
    }

    public func toggle(_ directory: ChangeTree) {
        let isReviewed = state(of: directory) != .all
        setReviewed(isReviewed, directory.allFiles)
        setExpanded(!isReviewed, directory)
    }

    private func setReviewed(_ isReviewed: Bool, _ files: [FileChange]) {
        guard let item else { return }
        phone.setReviewed(isReviewed, files, in: item)
        for file in files { fileExpansion[file.path] = !isReviewed }
    }

    // MARK: - Expansion

    public func isExpanded(_ file: FileChange) -> Bool {
        fileExpansion[file.path]
            ?? (state(of: file) != .reviewed && file.additions + file.deletions <= Self.largeDiffLines)
    }

    public func setExpanded(_ isExpanded: Bool, _ file: FileChange) {
        fileExpansion[file.path] = isExpanded
    }

    public func isExpanded(_ directory: ChangeTree) -> Bool {
        !collapsedDirectories.contains(directory.path)
    }

    public func setExpanded(_ isExpanded: Bool, _ directory: ChangeTree) {
        if isExpanded {
            collapsedDirectories.remove(directory.path)
        } else {
            collapsedDirectories.insert(directory.path)
        }
    }

    public func expandAll() {
        collapsedDirectories = []
        for file in files { fileExpansion[file.path] = true }
    }

    public func collapseReviewed() {
        for file in files where state(of: file) == .reviewed { fileExpansion[file.path] = false }
        func collapse(_ directory: ChangeTree) {
            if state(of: directory) == .all { collapsedDirectories.insert(directory.path) }
            directory.directories.forEach(collapse)
        }
        tree.directories.forEach(collapse)
    }

    /// Reopens files that lost their review, along with the directories around them.
    private func expandFilesChanged(since before: [String: ReviewState]) {
        for file in files where before[file.path] == .reviewed && state(of: file) != .reviewed {
            fileExpansion[file.path] = true
            collapsedDirectories = collapsedDirectories.filter { !file.path.hasPrefix($0 + "/") }
        }
    }
}
