/// The content of a screen that loads one value from a Mac.
public enum LoadState<Value: Sendable>: Sendable {
    case loading
    case loaded(Value)
    case failed(ClientError)
}
