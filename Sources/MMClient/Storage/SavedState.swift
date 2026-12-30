/// Everything the phone keeps, except tokens and source code.
struct SavedState: Codable, Equatable {
    var macs: [PairedMac] = []
    var ledger = ReviewLedger()
}
