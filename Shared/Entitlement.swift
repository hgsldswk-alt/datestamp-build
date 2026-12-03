import Foundation

struct Entitlement {
    var purchasedPro = false
    var hasPro: Bool { Launch.freePeriod || purchasedPro }
    var batchLimit: Int { hasPro ? 200 : 10 }

    func allows(count: Int) -> Bool { (1...batchLimit).contains(count) }
}

struct ExportLedger: Codable {
    private(set) var tasted: Set<StampStyle> = []
    private(set) var total = 0
    private(set) var batches = 0
    private(set) var days: Set<String> = []
    private(set) var dismissed: Set<Int> = []
    private(set) var lastRating: Date?
    private(set) var ratedVersions: Set<String> = []

    mutating func mergeTastes(_ stored: Set<StampStyle>) {
        tasted.formUnion(stored.filter(\.premium))
    }

    func allows(_ style: StampStyle, pro: Bool) -> Bool {
        pro || !style.premium || !tasted.contains(style)
    }

    mutating func success(style: StampStyle, pro: Bool, newBatch: Bool, now: Date = .now) {
        if style.premium && !pro { tasted.insert(style) }
        total += 1
        if newBatch { batches += 1 }
        let date = CaptureDate.manual(now)
        days.insert(StampFormat.numeric.label(date))
    }

    var pendingMilestone: Int? {
        [100, 1000].first { total >= $0 && !dismissed.contains($0) }
    }

    mutating func dismissMilestone(_ count: Int) {
        guard pendingMilestone == count else { return }
        dismissed.insert(count)
    }

    func shouldRate(version: String, now: Date = .now) -> Bool {
        days.count >= 2 && batches >= 2 && !ratedVersions.contains(version)
    }

    mutating func rated(version: String, now: Date = .now) {
        ratedVersions.insert(version)
        lastRating = now
    }
}
