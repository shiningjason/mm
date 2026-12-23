import CryptoKit
import Foundation
import MMTestSupport

@testable import MMGit

extension TestRepo {
    static let key = SymmetricKey(data: Data(repeating: 7, count: 32))

    func snapshot(of directory: URL? = nil, mainBranch: String? = nil) async throws -> WorktreeSnapshot {
        try await WorktreeReader(git: GitRunner(), fingerprintKey: Self.key)
            .snapshot(of: directory ?? url, mainBranch: mainBranch)
    }
}
