import MMCore

extension ContentKind {
    /// Explains why there is no content, or nil for text.
    var message: String? {
        switch self {
        case .text: nil
        case .binary: "二進位檔案"
        case .sensitive: "敏感檔案，不顯示內容"
        case .tooLarge: "內容太大，無法顯示"
        case .unreadable: "Mac 沒有權限讀取這個檔案"
        }
    }
}
