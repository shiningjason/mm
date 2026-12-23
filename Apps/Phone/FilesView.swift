import MMClient
import MMCore
import SwiftUI

struct DirectoryView: View {
    let client: APIClient
    let worktreeID: String
    let path: String

    var body: some View {
        LoadingView {
            try await client.tree(worktreeID: worktreeID, path: path)
        } content: { entries in
            List(entries) { entry in
                NavigationLink {
                    if entry.kind == .directory {
                        DirectoryView(client: client, worktreeID: worktreeID, path: entry.path)
                            .navigationTitle(entry.name)
                    } else {
                        SourceView(client: client, worktreeID: worktreeID, path: entry.path)
                            .navigationTitle(entry.name)
                    }
                } label: {
                    Label(entry.name, systemImage: icon(entry.kind))
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func icon(_ kind: TreeEntry.Kind) -> String {
        switch kind {
        case .directory: "folder"
        case .file: "doc.text"
        case .symlink: "arrow.up.right.square"
        }
    }
}

private struct SourceView: View {
    private struct Source {
        let kind: ContentKind
        let lines: [[SyntaxToken]]
    }

    let client: APIClient
    let worktreeID: String
    let path: String

    var body: some View {
        LoadingView {
            let file = try await client.file(worktreeID: worktreeID, path: path)
            return await Self.highlight(file)
        } content: { source in
            if let message = source.kind.message {
                ContentUnavailableView(message, systemImage: "doc")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(source.lines.indices, id: \.self) { index in
                            CodeLine(number: index + 1, marker: nil, tokens: source.lines[index])
                        }
                    }
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Runs off the main thread, because coloring a large file takes a while.
    nonisolated private static func highlight(_ file: FileContent) async -> Source {
        var highlighter = SyntaxHighlighter(path: file.path)
        let lines = (file.text ?? "").split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        return Source(kind: file.kind, lines: lines.map { highlighter.tokens(in: String($0)) })
    }
}

/// Loads a value when shown and lets the user pull to refresh or retry.
private struct LoadingView<Value: Sendable, Content: View>: View {
    let load: () async throws -> Value
    @ViewBuilder let content: (Value) -> Content
    @State private var result: Result<Value, ClientError>?

    var body: some View {
        Group {
            switch result {
            case nil: ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .success(let value): content(value).refreshable { await reload() }
            case .failure(let error):
                ContentUnavailableView {
                    Label(error.message, systemImage: "exclamationmark.triangle")
                } actions: {
                    Button("重試") { Task { await reload() } }
                }
            }
        }
        .task { if result == nil { await reload() } }
    }

    private func reload() async {
        do {
            result = .success(try await load())
        } catch let error as ClientError {
            result = .failure(error)
        } catch {
            // Cancelled by leaving the screen.
        }
    }
}
