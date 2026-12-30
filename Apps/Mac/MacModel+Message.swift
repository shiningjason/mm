import MMHost

extension MacModel.Problem {
    var message: String {
        switch self {
        case .settingsUnreadable(let reason): "無法讀取設定：\(reason)"
        case .serverFailed(let port): "無法啟動伺服器，連接埠 \(port) 可能被占用"
        case .serverStopped: "伺服器已停止，請重新開啟 mm"
        }
    }
}

extension MacModel.ActionError {
    var message: String {
        switch self {
        case .deviceNotRevoked(let reason): "無法移除裝置：\(reason)"
        case .invalidAddress: "Tailscale 位址不正確"
        }
    }
}
