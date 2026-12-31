import Foundation
import MMCore
import Observation

/// The state of one worktree's review screen: loaded diffs and what is expanded.
@MainActor @Observable
public final class ReviewModel {
    public enum DirectoryState: Sendable, Equatable {
        case none, partial, all
    }

    public enum Direction: Sendable {
        case previous, next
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
    /// Paths of files seen as reviewed, so that each reopens only once when it changes.
    @ObservationIgnored private var reviewedPaths: Set<String> = []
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

    // MARK: - Rows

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

    /// The file to scroll to from the topmost visible row, or nil at either end.
    public func fileRow(_ direction: Direction, from visibleRows: Set<String>) -> ChangeRow? {
        let rows = rows
        let top = rows.firstIndex { visibleRows.contains($0.id) } ?? 0
        return switch direction {
        case .next: rows.dropFirst(top + 1).first(where: \.isFile)
        case .previous: rows.prefix(top).last(where: \.isFile)
        }
    }

    // MARK: - Loading

    public func refresh() async {
        guard let item else { return }
        await phone.refresh(item)
        errors = [:]
    }

    /// Shows the file as loading, which makes its row load it again.
    public func retry(_ file: FileChange) { errors[file.path] = nil }

    public func loadDiff(of file: FileChange) async {
        guard let item else { return }
        do {
            let diff = try await phone.diff(of: file, in: item)
            diffs[file.path] = (diff.change, await Self.rows(for: diff))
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
        setReviewed([file], to: state(of: file) != .reviewed)
    }

    public func toggle(_ directory: ChangeTree) {
        let isReviewed = state(of: directory) != .all
        setReviewed(directory.allFiles, to: isReviewed)
        setExpanded(directory, to: !isReviewed)
    }

    private func setReviewed(_ files: [FileChange], to isReviewed: Bool) {
        guard let item else { return }
        phone.setReviewed(files, to: isReviewed, in: item)
        for file in files { fileExpansion[file.path] = !isReviewed }
        if isReviewed { reviewedPaths.formUnion(files.map(\.path)) }
    }

    // MARK: - Expansion

    public func isExpanded(_ file: FileChange) -> Bool {
        fileExpansion[file.path]
            ?? (state(of: file) != .reviewed && file.additions + file.deletions <= Self.largeDiffLines)
    }

    public func setExpanded(_ file: FileChange, to isExpanded: Bool) {
        fileExpansion[file.path] = isExpanded
    }

    public func isExpanded(_ directory: ChangeTree) -> Bool {
        !collapsedDirectories.contains(directory.path)
    }

    public func setExpanded(_ directory: ChangeTree, to isExpanded: Bool) {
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
    /// Call this when the screen opens and whenever `files` changes, since any refresh of the phone can change it.
    public func filesChanged() {
        for file in files {
            switch state(of: file) {
            case .unreviewed: break
            case .reviewed: reviewedPaths.insert(file.path)
            case .changedSinceReview:
                guard reviewedPaths.remove(file.path) != nil else { continue }
                fileExpansion[file.path] = true
                collapsedDirectories = collapsedDirectories.filter { !file.path.hasPrefix($0 + "/") }
            }
        }
    }
}
