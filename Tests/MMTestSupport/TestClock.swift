import Foundation
import Synchronization

/// A clock that moves only when told to.
package final class TestClock: Sendable {
    private let date = Mutex(Date(timeIntervalSince1970: 1_000_000))

    package init() {}

    package var now: Date { date.withLock { $0 } }

    package func advance(by interval: TimeInterval) {
        date.withLock { $0 += interval }
    }
}
