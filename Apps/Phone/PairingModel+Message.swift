import MMClient

extension PairingModel.Failure {
    var message: String {
        switch self {
        case .invalidLink: "這不是有效的配對連結"
        case .refused(let error): error.message
        case .notSaved(let reason): reason
        }
    }
}
