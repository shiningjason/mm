/// What the phone sends to pair.
public struct PairRequest: Codable, Sendable, Equatable {
    public var code: String
    public var deviceName: String

    public init(code: String, deviceName: String) {
        self.code = code
        self.deviceName = deviceName
    }
}
