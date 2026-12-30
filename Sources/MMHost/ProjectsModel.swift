import Foundation
import MMServer
import Observation

/// The state of the screen that decides what phones can read.
@MainActor @Observable
public final class ProjectsModel {
    private struct FoundProject {
        let id: String
        let name: String
        let worktrees: [Project.Worktree]
    }

    public private(set) var isScanning = false
    /// Paths of projects that could not be read.
    public private(set) var failures: [String] = []
    /// The system's reason why the last change could not be saved. The change had no effect.
    public private(set) var saveError: String?

    private var configuration: LibraryConfiguration
    private var found: [FoundProject] = []
    private var unreadableFolders: Set<URL> = []
    @ObservationIgnored private let library: WorktreeLibrary
    @ObservationIgnored private let directory: URL

    /// The library must already use the same configuration.
    init(library: WorktreeLibrary, configuration: LibraryConfiguration, directory: URL) {
        self.library = library
        self.configuration = configuration
        self.directory = directory
    }

    public var folders: [OpenedFolder] {
        configuration.roots.map { OpenedFolder(url: $0, isReadable: !unreadableFolders.contains($0)) }
    }

    public var projects: [Project] {
        found.map {
            Project(
                id: $0.id, name: $0.name, worktrees: $0.worktrees,
                isOpen: !configuration.excludedRepoIDs.contains($0.id),
                mainBranch: configuration.mainBranches[$0.id])
        }
    }

    // MARK: - Folders

    public func scan() async {
        isScanning = true
        defer { isScanning = false }
        let result = await library.refresh()
        found = Dictionary(grouping: result.worktrees, by: \.summary.repoID)
            .map { id, worktrees in
                FoundProject(
                    id: id, name: worktrees[0].summary.repoName,
                    worktrees: worktrees.map {
                        Project.Worktree(id: $0.summary.id, branch: $0.summary.branch, path: $0.url.path)
                    })
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        unreadableFolders = Set(result.unreadableRoots)
        failures = result.failures
    }

    public func addFolders(_ urls: [URL]) async {
        await change { $0.roots += urls.filter { !configuration.roots.contains($0) } }
        await scan()
    }

    public func removeFolder(_ folder: OpenedFolder) async {
        await change { $0.roots.removeAll { $0 == folder.url } }
        await scan()
    }

    // MARK: - Projects

    public func setOpen(_ project: Project, to isOpen: Bool) async {
        await change {
            if isOpen {
                $0.excludedRepoIDs.remove(project.id)
            } else {
                $0.excludedRepoIDs.insert(project.id)
            }
        }
    }

    /// An empty name goes back to finding the branch automatically.
    public func setMainBranch(of project: Project, to name: String) async {
        let name = name.trimmingCharacters(in: .whitespaces)
        await change { $0.mainBranches[project.id] = name.isEmpty ? nil : name }
    }

    // MARK: - Saving

    public func dismissError() { saveError = nil }

    private func change(_ body: (inout LibraryConfiguration) -> Void) async {
        var updated = configuration
        body(&updated)
        do {
            try updated.save(to: directory)
            configuration = updated
            await library.update(updated)
        } catch {
            saveError = error.localizedDescription
        }
    }
}
