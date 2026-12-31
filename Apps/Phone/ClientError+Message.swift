import MMClient

extension ClientError {
    var message: String {
        switch self {
        case .offline: "離線或正在睡眠"
        case .unpaired: "已取消配對，請重新配對"
        case .tokenUnreadable: "無法讀取配對資料，請解鎖 iPhone 後再試"
        case .macOutdated: "版本不相容，請更新 Mac 的 mm"
        case .phoneOutdated: "版本不相容，請更新 iPhone 的 mm"
        case .server(.invalidPairingCode): "配對碼已失效，請在 Mac 重新顯示"
        case .server(.notFound): "已不存在"
        case .server(.timedOut): "讀取逾時，請再試一次"
        case .server(.tooLarge): "內容太大，無法顯示"
        case .server(.gitFailed): "git 讀取失敗"
        case .server, .invalidResponse: "發生錯誤，請再試一次"
        }
    }
}
