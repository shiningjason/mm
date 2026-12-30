/// What a newly paired phone needs to use the API.
public struct PairResponse: Codable, Sendable, Equatable {
    public var token: String
    public var macID: String
    public var macName: String

    public init(token: String, macID: String, macName: String) {
        self.token = token
        self.macID = macID
        self.macName = macName
    }
}
