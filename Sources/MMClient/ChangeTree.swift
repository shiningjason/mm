import MMCore

/// A directory of changed files. Directories with a single subdirectory are merged.
public struct ChangeTree: Sendable, Equatable {
    /// Empty for the top level.
    public let path: String
    /// Path relative to the parent row, such as `src/deep`.
    public let name: String
    public let files: [FileChange]
    public let directories: [ChangeTree]

    public var allFiles: [FileChange] { directories.flatMap(\.allFiles) + files }

    init(_ files: [FileChange]) {
        self = Self.build(files.map { ($0.path.split(separator: "/").map(String.init), $0) }, path: "", name: "")
    }

    private init(path: String, name: String, files: [FileChange], directories: [ChangeTree]) {
        self.path = path
        self.name = name
        self.files = files
        self.directories = directories
    }

    private static func build(_ items: [([String], FileChange)], path: String, name: String) -> ChangeTree {
        let files = items.filter { $0.0.count == 1 }.map(\.1).sorted { $0.path < $1.path }
        let groups = Dictionary(grouping: items.filter { $0.0.count > 1 }, by: { $0.0[0] })
        let directories = groups.sorted { $0.key < $1.key }.map { child, items in
            build(
                items.map { (Array($0.0.dropFirst()), $0.1) },
                path: path.isEmpty ? child : "\(path)/\(child)", name: child)
        }
        if files.isEmpty, directories.count == 1, !path.isEmpty {
            let only = directories[0]
            return ChangeTree(
                path: only.path, name: "\(name)/\(only.name)", files: only.files, directories: only.directories)
        }
        return ChangeTree(path: path, name: name, files: files, directories: directories)
    }
}
